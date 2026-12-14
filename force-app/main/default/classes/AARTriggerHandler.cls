/**
 * @description SOL_00000012 - Componente E:
 *              Handler para el Trigger en FinServ__AccountAccountRelation__c.
 *              Garantiza la integridad y sincronización continua de los campos
 *              snapshot AAR_* (Nombre, Identificación, Teléfono, Email, etc.)
 *              en cualquier operación de alta o modificación de relaciones de participantes.
 * @author Solución SOL_00000012
 */
public without sharing class AARTriggerHandler {

    public static Boolean isTriggerDisabled = false;

    public static void handleBeforeInsert(List<FinServ__AccountAccountRelation__c> newRelations) {
        if (isTriggerDisabled || newRelations == null || newRelations.isEmpty()) return;
        populateParticipantSnapshots(newRelations);
    }

    public static void handleBeforeUpdate(List<FinServ__AccountAccountRelation__c> newRelations, Map<Id, FinServ__AccountAccountRelation__c> oldMap) {
        if (isTriggerDisabled || newRelations == null || newRelations.isEmpty()) return;

        List<FinServ__AccountAccountRelation__c> toProcess = new List<FinServ__AccountAccountRelation__c>();
        for (FinServ__AccountAccountRelation__c aar : newRelations) {
            FinServ__AccountAccountRelation__c oldAar = oldMap != null ? oldMap.get(aar.Id) : null;
            if (oldAar == null ||
                aar.FinServ__RelatedAccount__c != oldAar.FinServ__RelatedAccount__c ||
                aar.AAR_Lead_Participante__c != oldAar.AAR_Lead_Participante__c ||
                String.isBlank(aar.AAR_Nombre_Participante__c)) {
                toProcess.add(aar);
            }
        }

        if (!toProcess.isEmpty()) {
            populateParticipantSnapshots(toProcess);
        }
    }

    public static void handleAfterDelete(List<FinServ__AccountAccountRelation__c> oldRelations) {
        if (isTriggerDisabled || oldRelations == null || oldRelations.isEmpty()) return;

        Set<Id> candidateAccountIds = new Set<Id>();
        for (FinServ__AccountAccountRelation__c aar : oldRelations) {
            if (aar.FinServ__RelatedAccount__c != null) {
                candidateAccountIds.add(aar.FinServ__RelatedAccount__c);
            }
            if (aar.FinServ__Account__c != null) {
                candidateAccountIds.add(aar.FinServ__Account__c);
            }
        }
        if (!candidateAccountIds.isEmpty()) {
            TechnicalAccountCleanupService.cleanupUnusedTechnicalAccounts(candidateAccountIds);
        }
    }

    /**
     * @description Puebla los 9 campos snapshot AAR_* consultando la cuenta relacionada
     *              y, si es NoCustomer, consultando el Lead origen.
     */
    private static void populateParticipantSnapshots(List<FinServ__AccountAccountRelation__c> aars) {
        Set<Id> relatedAccountIds = new Set<Id>();
        Set<Id> leadIds = new Set<Id>();

        for (FinServ__AccountAccountRelation__c aar : aars) {
            if (aar.FinServ__RelatedAccount__c != null) {
                relatedAccountIds.add(aar.FinServ__RelatedAccount__c);
            }
            if (aar.AAR_Lead_Participante__c != null) {
                leadIds.add(aar.AAR_Lead_Participante__c);
            }
        }

        if (relatedAccountIds.isEmpty() && leadIds.isEmpty()) return;

        // Consultar cuentas relacionadas
        Map<Id, Account> accountsMap = new Map<Id, Account>();
        if (!relatedAccountIds.isEmpty()) {
            accountsMap = new Map<Id, Account>([
                SELECT Id, Name, FirstName, LastName, RecordType.DeveloperName, IsPersonAccount,
                       ACC_NumIdentificacion__c, ACC_TipoIdentificacion__c, ACC_RNC__c,
                       ACC_Genero__c, PersonBirthdate, Phone, PersonMobilePhone,
                       PersonEmail, ACC_Correo_Electronico_Cliente__c
                FROM Account
                WHERE Id IN :relatedAccountIds
            ]);
        }

        // Consultar teléfonos/emails preferentes en Vias_de_Contacto__c para clientes
        Map<Id, String> phoneByAccount = new Map<Id, String>();
        Map<Id, String> emailByAccount = new Map<Id, String>();
        if (!relatedAccountIds.isEmpty()) {
            for (Vias_de_Contacto__c via : [
                SELECT Id, VIA_Account__c, VIA_de_Contacto__c, VIA_Numero_Correo__c, VIA_Principal__c
                FROM Vias_de_Contacto__c
                WHERE VIA_Account__c IN :relatedAccountIds
                ORDER BY VIA_Principal__c DESC, CreatedDate DESC
            ]) {
                if (via.VIA_de_Contacto__c != null && via.VIA_de_Contacto__c.contains('TELÉFONO') && !phoneByAccount.containsKey(via.VIA_Account__c)) {
                    phoneByAccount.put(via.VIA_Account__c, via.VIA_Numero_Correo__c);
                }
                if (via.VIA_de_Contacto__c != null && via.VIA_de_Contacto__c.contains('CORREO') && !emailByAccount.containsKey(via.VIA_Account__c)) {
                    emailByAccount.put(via.VIA_Account__c, via.VIA_Numero_Correo__c);
                }
            }
        }

        // Detectar si alguna cuenta NoCustomer tiene el Lead ID en su nombre técnico
        for (Account acc : accountsMap.values()) {
            if (acc.RecordType != null && acc.RecordType.DeveloperName == 'NoCustomer' && String.isNotBlank(acc.Name)) {
                if (acc.Name.contains('TEMP-DOC-') || acc.Name.contains('TEMP DOC-')) {
                    String cleanLeadId = acc.Name.substringAfter('DOC-').trim();
                    if (cleanLeadId.length() >= 15) {
                        try {
                            Id parsedId = (Id) cleanLeadId;
                            leadIds.add(parsedId);
                        } catch (Exception ignoreId) {}
                    }
                }
            }
        }

        // Consultar Leads asociados a cuentas técnicas NoCustomer
        Map<Id, Lead> leadsMap = new Map<Id, Lead>();
        if (!leadIds.isEmpty()) {
            leadsMap = new Map<Id, Lead>([
                SELECT Id, Name, FirstName, LastName, LEA_TipoIdentificacion__c,
                       LEA_NumIdentificacion__c, LEA_RNC__c, Phone, MobilePhone,
                       Email, LEA_Genero__c, LEA_PersonBirthdate__c
                FROM Lead
                WHERE Id IN :leadIds
            ]);
        }

        // Recorrer AARs y poblar snapshots
        for (FinServ__AccountAccountRelation__c aar : aars) {
            Account relAcc = accountsMap.get(aar.FinServ__RelatedAccount__c);
            if (relAcc == null) continue;

            Boolean isNoCustomer = (relAcc.RecordType != null && relAcc.RecordType.DeveloperName == 'NoCustomer');

            if (!isNoCustomer) {
                // Cuenta Cliente Oficial (PersonAccount o PJ)
                aar.AAR_Es_Cliente_Activo__c = true;
                aar.AAR_Nombre_Participante__c = relAcc.Name;

                if (relAcc.IsPersonAccount) {
                    aar.AAR_Tipo_Identificacion__c = String.isNotBlank(relAcc.ACC_TipoIdentificacion__c) ? relAcc.ACC_TipoIdentificacion__c : 'Cédula';
                    aar.AAR_Numero_Identificacion__c = relAcc.ACC_NumIdentificacion__c;
                    aar.AAR_Genero__c = relAcc.ACC_Genero__c;
                    aar.AAR_Fecha_Nacimiento__c = relAcc.PersonBirthdate;
                    aar.AAR_Telefono__c = phoneByAccount.containsKey(relAcc.Id) ? phoneByAccount.get(relAcc.Id) : (String.isNotBlank(relAcc.PersonMobilePhone) ? relAcc.PersonMobilePhone : relAcc.Phone);
                    aar.AAR_Email__c = emailByAccount.containsKey(relAcc.Id) ? emailByAccount.get(relAcc.Id) : (String.isNotBlank(relAcc.PersonEmail) ? relAcc.PersonEmail : relAcc.ACC_Correo_Electronico_Cliente__c);
                } else {
                    aar.AAR_Tipo_Identificacion__c = 'RNC';
                    aar.AAR_Numero_Identificacion__c = relAcc.ACC_RNC__c;
                    aar.AAR_Telefono__c = phoneByAccount.containsKey(relAcc.Id) ? phoneByAccount.get(relAcc.Id) : relAcc.Phone;
                    aar.AAR_Email__c = emailByAccount.containsKey(relAcc.Id) ? emailByAccount.get(relAcc.Id) : relAcc.ACC_Correo_Electronico_Cliente__c;
                }
            } else {
                // Cuenta Técnica NoCustomer
                aar.AAR_Es_Cliente_Activo__c = false;

                Lead l = null;
                if (aar.AAR_Lead_Participante__c != null && leadsMap.containsKey(aar.AAR_Lead_Participante__c)) {
                    l = leadsMap.get(aar.AAR_Lead_Participante__c);
                } else if (String.isNotBlank(relAcc.Name)) {
                    for (Id lId : leadsMap.keySet()) {
                        if (relAcc.Name.contains(String.valueOf(lId))) {
                            l = leadsMap.get(lId);
                            aar.AAR_Lead_Participante__c = lId;
                            break;
                        }
                    }
                }

                if (l != null) {
                    aar.AAR_Nombre_Participante__c = l.Name;
                    aar.AAR_Tipo_Identificacion__c = l.LEA_TipoIdentificacion__c;
                    aar.AAR_Numero_Identificacion__c = String.isNotBlank(l.LEA_NumIdentificacion__c) ? l.LEA_NumIdentificacion__c : l.LEA_RNC__c;
                    aar.AAR_Telefono__c = String.isNotBlank(l.MobilePhone) ? l.MobilePhone : l.Phone;
                    aar.AAR_Email__c = l.Email;
                    aar.AAR_Genero__c = l.LEA_Genero__c;
                    aar.AAR_Fecha_Nacimiento__c = l.LEA_PersonBirthdate__c;
                }
            }
        }
    }
}