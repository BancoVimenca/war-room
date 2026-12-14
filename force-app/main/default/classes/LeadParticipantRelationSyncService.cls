/**
 * @description SOL_00000012 - Componente A:
 *              Servicio desacoplado para sincronización y reconciliación de relaciones AAR
 *              al momento de la conversión de prospectos (Leads) de personas físicas o jurídicas.
 *              - Si el Lead convertido era participante de una Empresa Jurídica activa (apuntando a cuenta NoCustomer),
 *                re-vincula la AAR hacia la nueva cuenta cliente (PersonAccount o PJ).
 *              - Si el Lead convertido es participante de un Candidato Jurídico pendiente,
 *                actualiza la referencia del participante para que apunte a la nueva cuenta cliente.
 *              - Homologa los campos snapshot AAR_* en las relaciones generadas.
 * @author Solución SOL_00000012
 */
public without sharing class LeadParticipantRelationSyncService {

    /**
     * @description Invocable desde LeadConversionQueue o triggers tras la conversión.
     * @param convertedLeadIds Conjunto de IDs de Leads que completaron conversión.
     */
    public static void syncParticipantRelationsOnConversion(Set<Id> convertedLeadIds) {
        if (convertedLeadIds == null || convertedLeadIds.isEmpty()) {
            return;
        }

        try {
            // 1. Consultar Leads convertidos con sus cuentas de destino
            Map<Id, Lead> convertedLeadsMap = new Map<Id, Lead>([
                SELECT Id, Name, FirstName, LastName, MiddleName,
                       IsConverted, ConvertedAccountId, ConvertedContactId,
                       LEA_NumIdentificacion__c, LEA_TipoIdentificacion__c,
                       LEA_RNC__c, Phone, MobilePhone, Email,
                       LEA_Genero__c, LEA_PersonBirthdate__c
                FROM Lead
                WHERE Id IN :convertedLeadIds AND IsConverted = true
            ]);

            if (convertedLeadsMap.isEmpty()) {
                return;
            }

            // 2. Ejecutar Sub-escenario A1: Re-vincular AARs en empresas clientes que apuntan a NoCustomer
            syncAARsInClientCompanies(convertedLeadsMap);

            // 3. Ejecutar Sub-escenario A2: Actualizar participantes en candidatos jurídicos pendientes
            syncParticipantsInPendingLeadCompanies(convertedLeadsMap);

            // 4. Eliminar cuentas técnicas NoCustomer (TEMP-DOC-*) que ya dejaron de utilizarse
            TechnicalAccountCleanupService.cleanupTechnicalAccountsForConvertedLeads(convertedLeadsMap);

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'ERROR LeadParticipantRelationSyncService.syncParticipantRelationsOnConversion: ' + e.getMessage());
            System.debug(LoggingLevel.ERROR, e.getStackTraceString());
        }
    }

    /**
     * @description Sub-escenario A1:
     *              Detecta AARs de participantes en Cuentas jurídicas clientes donde la cuenta relacionada
     *              es una cuenta técnica NoCustomer asociada al Lead (o por Participante__c).
     *              Remueve la AAR obsoleta y crea la nueva AAR apuntando a la cuenta cliente (PersonAccount/PJ).
     */
    @TestVisible
    private static void syncAARsInClientCompanies(Map<Id, Lead> convertedLeadsMap) {
        Set<Id> leadIds = convertedLeadsMap.keySet();

        // Obtener cuentas técnicas intermedias por nombre técnico
        Set<String> techAccountNames = new Set<String>();
        for (Id lId : leadIds) {
            techAccountNames.add('TEMP-DOC-' + lId);
            techAccountNames.add('TEMP DOC-' + lId);
        }

        // Buscar cuentas NoCustomer asociadas
        Map<Id, Id> noCustToLeadIdMap = new Map<Id, Id>();
        for (Account acc : [
            SELECT Id, Name 
            FROM Account 
            WHERE RecordType.DeveloperName = 'NoCustomer'
              AND Name IN :techAccountNames
        ]) {
            for (Id lId : leadIds) {
                if (acc.Name != null && acc.Name.contains(String.valueOf(lId))) {
                    noCustToLeadIdMap.put(acc.Id, lId);
                }
            }
        }

        // Buscar también por registros Participante__c vinculados al Lead participante
        List<Participante__c> parts = [
            SELECT Id, PAR_Cliente__c, Participante__c, PAR_Candidato__c, PAR_Participante_Candidato__c,
                   PAR_Cargo__c, PAR_Porcentaje__c, PAR_Tipo__c,
                   VFS_RepresentanteLegal__c, VFS_FirmanteAutorizado__c,
                   VFS_FirmanteConozcaCliente__c, VFS_FirmanteDeContratoAutorizado__c,
                   VFS_LimiteFirmantesContratos__c, VFS_LImiteFirmantesKYC__c
            FROM Participante__c
            WHERE PAR_Participante_Candidato__c IN :leadIds
              AND PAR_Cliente__c != null
              AND Participante__c != null
        ];

        for (Participante__c p : parts) {
            noCustToLeadIdMap.put(p.Participante__c, p.PAR_Participante_Candidato__c);
        }

        if (noCustToLeadIdMap.isEmpty()) {
            return;
        }

        // Consultar AARs asociadas a estas cuentas NoCustomer en empresas jurídicas clientes
        List<FinServ__AccountAccountRelation__c> aarsToReplace = [
            SELECT Id, Name, FinServ__Account__c, FinServ__Account__r.Name,
                   FinServ__RelatedAccount__c, FinServ__Role__c,
                   AAR_Cargo__c, AAR_Porcentaje__c, AAR_Tipo__c, AAR_Tipo_Accionista__c,
                   AAR_RepresentanteLegal__c, AAR_Firmante_autorizado__c,
                   AAR_FirmanteConozcaCliente__c, AAR_FirmanteDeContratoAutorizado__c,
                   AAR_LimiteFirmantesContratos__c, AAR_LimiteFirmantesKYC__c,
                   FinServ__IsShareholder__c, FinServ__TotalSharePercent__c,
                   RecordTypeId
            FROM FinServ__AccountAccountRelation__c
            WHERE FinServ__RelatedAccount__c IN :noCustToLeadIdMap.keySet()
              AND FinServ__Account__r.RecordType.DeveloperName IN ('Personas_Juridicas', 'PersonAccount')
        ];

        if (aarsToReplace.isEmpty()) {
            return;
        }

        List<FinServ__AccountAccountRelation__c> newAars = new List<FinServ__AccountAccountRelation__c>();
        List<FinServ__AccountAccountRelation__c> oldAarsToDelete = new List<FinServ__AccountAccountRelation__c>();

        for (FinServ__AccountAccountRelation__c oldAar : aarsToReplace) {
            Id lId = noCustToLeadIdMap.get(oldAar.FinServ__RelatedAccount__c);
            if (lId == null || !convertedLeadsMap.containsKey(lId)) continue;

            Lead l = convertedLeadsMap.get(lId);
            if (l.ConvertedAccountId == null) continue;

            // Construir nueva AAR apuntando a la cuenta real
            FinServ__AccountAccountRelation__c newAar = new FinServ__AccountAccountRelation__c();
            newAar.FinServ__Account__c = oldAar.FinServ__Account__c;
            newAar.FinServ__RelatedAccount__c = l.ConvertedAccountId;
            newAar.FinServ__Role__c = oldAar.FinServ__Role__c;
            newAar.FinServ__Active__c = true;
            newAar.RecordTypeId = oldAar.RecordTypeId;

            // Atributos operacionales
            newAar.AAR_Cargo__c = oldAar.AAR_Cargo__c;
            newAar.AAR_Porcentaje__c = oldAar.AAR_Porcentaje__c;
            newAar.AAR_Tipo__c = oldAar.AAR_Tipo__c;
            newAar.AAR_Tipo_Accionista__c = oldAar.AAR_Tipo_Accionista__c;
            newAar.AAR_RepresentanteLegal__c = oldAar.AAR_RepresentanteLegal__c;
            newAar.AAR_Firmante_autorizado__c = oldAar.AAR_Firmante_autorizado__c;
            newAar.AAR_FirmanteConozcaCliente__c = oldAar.AAR_FirmanteConozcaCliente__c;
            newAar.AAR_FirmanteDeContratoAutorizado__c = oldAar.AAR_FirmanteDeContratoAutorizado__c;
            newAar.AAR_LimiteFirmantesContratos__c = oldAar.AAR_LimiteFirmantesContratos__c;
            newAar.AAR_LimiteFirmantesKYC__c = oldAar.AAR_LimiteFirmantesKYC__c;
            newAar.FinServ__IsShareholder__c = oldAar.FinServ__IsShareholder__c;
            newAar.FinServ__TotalSharePercent__c = oldAar.FinServ__TotalSharePercent__c;

            // Componente C: Campos snapshot unificados de la relación
            populateAARSnapshotFromLead(newAar, l);
            newAar.AAR_Es_Cliente_Activo__c = true;

            newAars.add(newAar);
            oldAarsToDelete.add(oldAar);
        }

        // Insertar nuevas AARs y remover obsoletas
        if (!newAars.isEmpty()) {
            Database.SaveResult[] srList = Database.insert(newAars, false);
            for (Database.SaveResult sr : srList) {
                if (!sr.isSuccess()) {
                    System.debug(LoggingLevel.WARN, 'Error insertando nueva AAR reconciliada: ' + sr.getErrors());
                }
            }
        }

        if (!oldAarsToDelete.isEmpty()) {
            Database.DeleteResult[] drList = Database.delete(oldAarsToDelete, false);
            for (Database.DeleteResult dr : drList) {
                if (!dr.isSuccess()) {
                    System.debug(LoggingLevel.WARN, 'Error eliminando AAR obsoleta: ' + dr.getErrors());
                }
            }
        }
    }

    /**
     * @description Sub-escenario A2:
     *              Si el Lead convertido figura como participante de un Candidato Jurídico que aún no se convierte,
     *              actualiza el registro Participante__c del Lead principal para que su cuenta asignada
     *              sea la nueva cuenta cliente (ConvertedAccountId).
     */
    @TestVisible
    private static void syncParticipantsInPendingLeadCompanies(Map<Id, Lead> convertedLeadsMap) {
        Set<Id> leadIds = convertedLeadsMap.keySet();

        List<Participante__c> pendingParts = [
            SELECT Id, PAR_Candidato__c, PAR_Participante_Candidato__c, Participante__c,
                   PAR_Cargo__c, PAR_Porcentaje__c, PAR_Tipo__c,
                   VFS_RepresentanteLegal__c, VFS_FirmanteAutorizado__c,
                   VFS_FirmanteConozcaCliente__c, VFS_FirmanteDeContratoAutorizado__c,
                   VFS_LimiteFirmantesContratos__c, VFS_LImiteFirmantesKYC__c
            FROM Participante__c
            WHERE PAR_Participante_Candidato__c IN :leadIds
              AND PAR_Candidato__c != null
              AND PAR_Candidato__r.IsConverted = false
        ];

        if (pendingParts.isEmpty()) {
            return;
        }

        List<Participante__c> partsToInsert = new List<Participante__c>();
        List<Participante__c> partsToDelete = new List<Participante__c>();

        for (Participante__c p : pendingParts) {
            Lead convertedLead = convertedLeadsMap.get(p.PAR_Participante_Candidato__c);
            if (convertedLead == null || convertedLead.ConvertedAccountId == null) continue;

            // Si ya apunta a la cuenta convertida, no hacer nada
            if (p.Participante__c == convertedLead.ConvertedAccountId) continue;

            // Participante__c.Participante__c es Master-Detail a Account: clonar con nueva cuenta y eliminar anterior
            Participante__c newPart = p.clone(false, true, false, false);
            newPart.Participante__c = convertedLead.ConvertedAccountId;
            newPart.PAR_Candidato__c = p.PAR_Candidato__c;
            newPart.PAR_Participante_Candidato__c = p.PAR_Participante_Candidato__c;

            partsToInsert.add(newPart);
            partsToDelete.add(p);
        }

        if (!partsToInsert.isEmpty()) {
            Database.insert(partsToInsert, false);
        }
        if (!partsToDelete.isEmpty()) {
            Database.delete(partsToDelete, false);
        }
    }

    /**
     * @description Poblar campos snapshot unificados del Componente C a partir del Lead
     */
    public static void populateAARSnapshotFromLead(FinServ__AccountAccountRelation__c aar, Lead l) {
        if (aar == null || l == null) return;

        aar.AAR_Nombre_Participante__c = l.Name;
        aar.AAR_Tipo_Identificacion__c = l.LEA_TipoIdentificacion__c;
        aar.AAR_Numero_Identificacion__c = String.isNotBlank(l.LEA_NumIdentificacion__c) ? l.LEA_NumIdentificacion__c : l.LEA_RNC__c;
        aar.AAR_Telefono__c = String.isNotBlank(l.MobilePhone) ? l.MobilePhone : l.Phone;
        aar.AAR_Email__c = l.Email;
        aar.AAR_Genero__c = l.LEA_Genero__c;
        aar.AAR_Fecha_Nacimiento__c = l.LEA_PersonBirthdate__c;
        aar.AAR_Lead_Participante__c = l.Id;
    }
}