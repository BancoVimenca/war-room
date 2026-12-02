/**
 * @description       : Batch de Auditoría de Campos Obligatorios y Gestión de Notificaciones (Componente 1 - SOL-0197 / BVWAR-292)
 *                      - Para clientes con ejecutivo: Despacha correo individual con viñetas de faltantes y link directo.
 *                      - Para clientes en los 10 usuarios de sucursales: Agrupa casos y envía un CSV/HTML consolidado
 *                        al Encargado General de Sucursales (Laura Reynoso: lreynoso@bv.com.do en QA).
 * @author            : @dev-salesforce / Keystone Advisors
 * @group             : PLA Vimenca
 * @last modified on  : 2026-11-14
**/
public with sharing class VFS_PLAAuditBatch implements Database.Batchable<sObject>, Database.Stateful {

    @TestVisible
    private List<BranchIncompleteCase> branchCases;
    @TestVisible
    private Map<String, List<ExecIncompleteCase>> execCasesByEmail;
    
    public Integer totalEvaluated;
    public Integer totalComplete;
    public Integer totalIncompleteExec;
    public Integer totalIncompleteBranch;

    private List<String> branchManagerEmails;

    public class BranchIncompleteCase {
        public String branchCode { get; set; }
        public String branchName { get; set; }
        public String clientName { get; set; }
        public String personType { get; set; }
        public String idType { get; set; }
        public String idNumber { get; set; }
        public String missingFieldsPLA { get; set; }
        public String contactWarnings { get; set; }
        public String recordUrl { get; set; }
    }

    public class ExecIncompleteCase {
        public String ownerName { get; set; }
        public String clientName { get; set; }
        public String personType { get; set; }
        public String idType { get; set; }
        public String idNumber { get; set; }
        public String missingFieldsPLA { get; set; }
        public String contactWarnings { get; set; }
        public String recordUrl { get; set; }
    }

    public VFS_PLAAuditBatch() {
        this.branchCases = new List<BranchIncompleteCase>();
        this.execCasesByEmail = new Map<String, List<ExecIncompleteCase>>();
        this.totalEvaluated = 0;
        this.totalComplete = 0;
        this.totalIncompleteExec = 0;
        this.totalIncompleteBranch = 0;
        // Laura Reynoso (Encargada de Sucursales en QA) y Rodrigo Díaz (Validación Técnica)
        this.branchManagerEmails = new List<String>{ 'lreynoso@bv.com.do', 'rdiazg@keystoneadvisors.cl' };
    }

    public VFS_PLAAuditBatch(String supervisorEmail) {
        this();
        if (String.isNotBlank(supervisorEmail)) {
            if (!this.branchManagerEmails.contains(supervisorEmail)) {
                this.branchManagerEmails.add(supervisorEmail);
            }
        }
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Name, FirstName, MiddleName, LastName, Suffix,
                   isPersonAccount, ACC_Persona_Fisica__c, ACC_INT_TipoPersona__c,
                   ACC_TipoIdentificacion__c, ACC_INT_Tipo_de_identificacion__c, ACC_NumIdentificacion__c, FinServ__IndividualId__c,
                   PersonBirthdate, ACC_Fecha_Fundacion__c, ACC_Nacionalidad__c, ACC_INT_Nacionalidad__c,
                   ACC_Estado_Civil__c, PersonEmail, ACC_Correo_Electronico_Cliente__c, PersonMobilePhone, Phone,
                   ACC_RNC__c, ACC_Nombre_Corto_Comercial__c, ACC_INT_Tipo_Estructura_Juridica__c,
                   ACC_Rango_de_Transacciones_estimadas__c, ACC_Persona_PEP__c,
                   ACC_Pais_Nacimiento__c, ACC_INT_Pais_Nacimiento__c, ACC_Pais_Residencia_Legal__c, ACC_INT_Pais_Residencia_Legal__c,
                   ACC_Total_Activos__c, ACC_Ventas_Ingresos_Anuales__c, ACC_Actividad_Economica__c, ACC_Tipo_Actividad__c,
                   Industry, OwnerId, Owner.Name, Owner.Email, Owner.IsActive, Owner.Alias
            FROM Account
            WHERE ACC_Estado__c = 'ACTIVO'
              AND ACC_Calificacion_de_cliente__c = null
              AND RecordType.DeveloperName IN ('PersonAccount', 'Personas_Juridicas')
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Account> scope) {
        // Conmutador Administrativo ON/OFF vía Custom Setting PLA_Configuracion__c
        PLA_Configuracion__c config = PLA_Configuracion__c.getInstance();
        if (config != null && config.Id != null) {
            if (!config.Activo__c || !config.Auditoria_Activa__c) {
                System.debug('VFS_PLAAuditBatch: Proceso de auditoría pausado administrativamente vía PLA_Configuracion__c');
                return;
            }
        }

        this.totalEvaluated += scope.size();

        // 0. Auto-reparación preventiva y normalización de valores por defecto autorizados
        List<Account> accountsToFix = new List<Account>();
        for (Account a : scope) {
            Account fixAcc = new Account(Id = a.Id);
            Boolean needsFix = false;

            if (a.isPersonAccount && !a.ACC_Persona_Fisica__c) {
                fixAcc.ACC_Persona_Fisica__c = true;
                a.ACC_Persona_Fisica__c = true;
                needsFix = true;
            }

            Boolean isPhysical = a.isPersonAccount || a.ACC_Persona_Fisica__c;
            if (isPhysical) {
                if (String.isBlank(a.ACC_Rango_de_Transacciones_estimadas__c)) {
                    fixAcc.ACC_Rango_de_Transacciones_estimadas__c = '1';
                    a.ACC_Rango_de_Transacciones_estimadas__c = '1';
                    needsFix = true;
                }
                if (String.isBlank(a.ACC_INT_Pais_Residencia_Legal__c) && String.isBlank(a.ACC_Pais_Residencia_Legal__c)) {
                    fixAcc.ACC_INT_Pais_Residencia_Legal__c = 'REPUBLICA DOMINICANA';
                    a.ACC_INT_Pais_Residencia_Legal__c = 'REPUBLICA DOMINICANA';
                    needsFix = true;
                }
            } else {
                if (String.isBlank(a.ACC_INT_Tipo_de_identificacion__c) && String.isBlank(a.ACC_TipoIdentificacion__c)) {
                    fixAcc.ACC_INT_Tipo_de_identificacion__c = 'RNC';
                    a.ACC_INT_Tipo_de_identificacion__c = 'RNC';
                    needsFix = true;
                }
            }

            if (needsFix) {
                accountsToFix.add(fixAcc);
            }
        }
        if (!accountsToFix.isEmpty()) {
            Database.update(accountsToFix, false);
        }

        Set<Id> accountIds = new Map<Id, Account>(scope).keySet();
        Set<Id> industryIds = new Set<Id>();

        for (Account a : scope) {
            if (String.isNotBlank(a.Industry)) {
                try {
                    Id validId = (Id)a.Industry;
                    industryIds.add(validId);
                } catch (Exception exId) {
                    // Si el campo Industry contiene un texto libre o picklist en vez de Id
                }
            }
            if (a.ACC_Actividad_Economica__c != null) {
                industryIds.add(a.ACC_Actividad_Economica__c);
            }
        }

        Map<Id, String> activityCodeMap = new Map<Id, String>();
        if (!industryIds.isEmpty()) {
            for (Datos_Maestros__c dm : [SELECT Id, DM_Direccion__c, DM_Codigo__c FROM Datos_Maestros__c WHERE Id IN :industryIds]) {
                String code = String.isNotBlank(dm.DM_Direccion__c) ? dm.DM_Direccion__c : dm.DM_Codigo__c;
                activityCodeMap.put(dm.Id, code);
            }
        }

        Map<Id, Informacion_Financiera__c> infoFinancieraMap = new Map<Id, Informacion_Financiera__c>();
        for (Informacion_Financiera__c inf : [
            SELECT Id, INF_Cuenta__c, INF_INT_Origen_de_los_recursos__c 
            FROM Informacion_Financiera__c 
            WHERE INF_Cuenta__c IN :accountIds
        ]) {
            infoFinancieraMap.put(inf.INF_Cuenta__c, inf);
        }

        Map<Id, FinServ__Employment__c> employmentMap = new Map<Id, FinServ__Employment__c>();
        for (FinServ__Employment__c emp : [
            SELECT Id, FinServ__Contact__r.AccountId, FinServ__Occupation__c 
            FROM FinServ__Employment__c 
            WHERE FinServ__Contact__r.AccountId IN :accountIds
        ]) {
            employmentMap.put(emp.FinServ__Contact__r.AccountId, emp);
        }

        Map<Id, FinServ__FinancialAccountRole__c> accionistaMap = new Map<Id, FinServ__FinancialAccountRole__c>();
        Map<Id, FinServ__FinancialAccountRole__c> repLegalMap = new Map<Id, FinServ__FinancialAccountRole__c>();

        for (FinServ__FinancialAccountRole__c role : [
            SELECT Id, FinServ__FinancialAccount__r.FinServ__PrimaryOwner__c,
                   OwnershipPercentage__c, FinServ__Role__c,
                   FinServ__RelatedAccount__r.ACC_INT_Tipo_de_identificacion__c,
                   FinServ__RelatedAccount__r.ACC_TipoIdentificacion__c,
                   FinServ__RelatedAccount__r.ACC_INT_Nacionalidad__c,
                   FinServ__RelatedAccount__r.ACC_Nacionalidad__c
            FROM FinServ__FinancialAccountRole__c 
            WHERE FinServ__FinancialAccount__r.FinServ__PrimaryOwner__c IN :accountIds
        ]) {
            if (role.FinServ__Role__c == 'Accionista') {
                accionistaMap.put(role.FinServ__FinancialAccount__r.FinServ__PrimaryOwner__c, role);
            } else if (role.FinServ__Role__c == 'Representante Legal') {
                repLegalMap.put(role.FinServ__FinancialAccount__r.FinServ__PrimaryOwner__c, role);
            }
        }

        Set<String> branchAliases = new Set<String>{
            'sprinc', 'smega', 'sstgo', 'sloved', 'spas27', 'sbav', 'sindep', 'spatcol', 'sagora', 'sucurs'
        };

        String baseUrl = URL.getOrgDomainUrl().toExternalForm();
        List<Messaging.SingleEmailMessage> execEmails = new List<Messaging.SingleEmailMessage>();

        for (Account acc : scope) {
            String actCode = null;
            if (acc.ACC_Actividad_Economica__c != null && activityCodeMap.containsKey(acc.ACC_Actividad_Economica__c)) {
                actCode = activityCodeMap.get(acc.ACC_Actividad_Economica__c);
            } else if (String.isNotBlank(acc.Industry)) {
                try {
                    actCode = activityCodeMap.get((Id)acc.Industry);
                } catch (Exception e) {}
            }

            Informacion_Financiera__c inf = infoFinancieraMap.get(acc.Id);
            FinServ__Employment__c emp = employmentMap.get(acc.Id);
            FinServ__FinancialAccountRole__c accRole = accionistaMap.get(acc.Id);
            FinServ__FinancialAccountRole__c repRole = repLegalMap.get(acc.Id);

            VFS_PLADataIntegrityService.AuditResult audit = VFS_PLADataIntegrityService.auditAccount(
                acc, inf, accRole, repRole, emp, actCode
            );

            if (audit.isComplete) {
                this.totalComplete++;
            } else {
                Boolean isBranchUser = false;
                if (acc.Owner != null && acc.Owner.Alias != null && branchAliases.contains(acc.Owner.Alias.toLowerCase())) {
                    isBranchUser = true;
                } else if (acc.Owner != null && acc.Owner.Name != null && acc.Owner.Name.toLowerCase().contains('sucursal')) {
                    isBranchUser = true;
                }

                String idNumber = '';
                if (acc.isPersonAccount) {
                    if (String.isNotBlank(acc.ACC_NumIdentificacion__c)) {
                        idNumber = acc.ACC_NumIdentificacion__c;
                    } else if (String.isNotBlank(acc.FinServ__IndividualId__c)) {
                        idNumber = acc.FinServ__IndividualId__c;
                    }
                } else {
                    idNumber = String.isNotBlank(acc.ACC_RNC__c) ? acc.ACC_RNC__c : '';
                }

                String effectiveIdType = String.isNotBlank(acc.ACC_TipoIdentificacion__c) ? acc.ACC_TipoIdentificacion__c : acc.ACC_INT_Tipo_de_identificacion__c;
                String fullLink = baseUrl + '/' + acc.Id;

                if (isBranchUser) {
                    this.totalIncompleteBranch++;
                    BranchIncompleteCase bCase = new BranchIncompleteCase();
                    bCase.branchCode = String.isNotBlank(acc.Owner.Alias) ? acc.Owner.Alias : 'N/D';
                    bCase.branchName = acc.Owner.Name;
                    bCase.clientName = acc.Name;
                    bCase.personType = acc.isPersonAccount ? 'Física' : 'Jurídica';
                    bCase.idType = String.isNotBlank(effectiveIdType) ? effectiveIdType : 'N/D';
                    bCase.idNumber = String.isNotBlank(idNumber) ? idNumber : 'Sin Identificación';
                    bCase.missingFieldsPLA = audit.missingFieldsSummary;
                    bCase.contactWarnings = audit.contactWarningsSummary;
                    bCase.recordUrl = fullLink;
                    this.branchCases.add(bCase);
                } else {
                    this.totalIncompleteExec++;
                    if (acc.Owner != null && String.isNotBlank(acc.Owner.Email) && acc.Owner.IsActive) {
                        String execEmail = acc.Owner.Email.trim().toLowerCase();
                        if (!this.execCasesByEmail.containsKey(execEmail)) {
                            this.execCasesByEmail.put(execEmail, new List<ExecIncompleteCase>());
                        }
                        ExecIncompleteCase eCase = new ExecIncompleteCase();
                        eCase.ownerName = acc.Owner.Name;
                        eCase.clientName = acc.Name;
                        eCase.personType = acc.isPersonAccount ? 'Física' : 'Jurídica';
                        eCase.idType = String.isNotBlank(effectiveIdType) ? effectiveIdType : 'N/D';
                        eCase.idNumber = String.isNotBlank(idNumber) ? idNumber : 'Sin Identificación';
                        eCase.missingFieldsPLA = audit.missingFieldsSummary;
                        eCase.contactWarnings = audit.contactWarningsSummary;
                        eCase.recordUrl = fullLink;
                        this.execCasesByEmail.get(execEmail).add(eCase);
                    }
                }
            }
        }
    }

    public void finish(Database.BatchableContext bc) {
        if (!this.execCasesByEmail.isEmpty()) {
            sendExecutiveConsolidatedReports();
        }
        if (!this.branchCases.isEmpty() && !this.branchManagerEmails.isEmpty()) {
            sendBranchConsolidatedReport();
        }

        System.debug('=== FIN VFS_PLAAuditBatch ===');
        System.debug('Evaluados: ' + this.totalEvaluated + ' | Completos: ' + this.totalComplete + 
                     ' | Incompletos Ejecutivo: ' + this.totalIncompleteExec + 
                     ' | Incompletos Sucursales: ' + this.totalIncompleteBranch);
    }

    private void sendExecutiveConsolidatedReports() {
        List<Messaging.SingleEmailMessage> emailsToSend = new List<Messaging.SingleEmailMessage>();

        for (String execEmail : this.execCasesByEmail.keySet()) {
            List<ExecIncompleteCase> cases = this.execCasesByEmail.get(execEmail);
            if (cases == null || cases.isEmpty()) {
                continue;
            }

            String ownerName = cases[0].ownerName;
            Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
            mail.setToAddresses(new List<String>{ execEmail });
            mail.setSubject('⚠️ [PLA Vimenca] Resumen de Regularización PLA - ' + cases.size() + ' Clientes Pendientes');

            String csvContent = 'Nombre_Cliente,Tipo_Persona,Tipo_Identificacion,Numero_Identificacion_o_RNC,Campos_Faltantes_PLA,Alertas_Contactabilidad,Enlace_Salesforce\n';
            for (ExecIncompleteCase c : cases) {
                csvContent += '"' + c.clientName.replace('"', '""') + '","' +
                              c.personType + '","' +
                              c.idType + '","' +
                              c.idNumber + '","' +
                              c.missingFieldsPLA.replace('"', '""') + '","' +
                              c.contactWarnings.replace('"', '""') + '","' +
                              c.recordUrl + '"\n';
            }

            String htmlBody = '<div style="font-family: Arial, sans-serif; color: #333333; line-height: 1.5;">' +
                '<h2 style="color: #003366;">Resumen Consolidado de Regularización PLA</h2>' +
                '<p>Estimado(a) <b>' + ownerName + '</b>,</p>' +
                '<p>Se han identificado <b>' + cases.size() + ' clientes</b> asignados a su cartera con campos o datos de contactabilidad pendientes para la matriz de precalificación de riesgo PLA.</p>' +
                '<p>Para evitar múltiples notificaciones individuales, se adjunta un único archivo CSV (<b>Clientes_Pendientes_PLA.csv</b>) con el detalle completo, los campos faltantes y el enlace directo a cada ficha en Salesforce.</p>' +
                '<p style="font-size: 11px; color: #7f8c8d;">Este proceso es automatizado por el Sistema de Prevención de Lavado de Activos (PLA) de Banco Vimenca.</p>' +
                '</div>';

            mail.setHtmlBody(htmlBody);

            Messaging.EmailFileAttachment csvAttachment = new Messaging.EmailFileAttachment();
            csvAttachment.setFileName('Clientes_Pendientes_PLA.csv');
            csvAttachment.setBody(Blob.valueOf(csvContent));
            csvAttachment.setContentType('text/csv');
            mail.setFileAttachments(new List<Messaging.EmailFileAttachment>{ csvAttachment });

            emailsToSend.add(mail);
        }

        if (!emailsToSend.isEmpty()) {
            try {
                Messaging.sendEmail(emailsToSend, false);
            } catch (Exception ex) {
                System.debug('Error enviando correos consolidados a ejecutivos: ' + ex.getMessage());
            }
        }
    }

    private void sendBranchConsolidatedReport() {
        Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
        mail.setToAddresses(this.branchManagerEmails);
        mail.setSubject('📊 [PLA Vimenca] Informe Consolidado de Sucursales - Clientes con Datos Incompletos');

        String csvContent = 'Codigo_Sucursal,Nombre_Sucursal,Nombre_Cliente,Tipo_Persona,Tipo_Identificacion,Numero_Identificacion_o_RNC,Campos_Faltantes_PLA,Pendientes_Contacto,Enlace_Salesforce\n';
        for (BranchIncompleteCase c : this.branchCases) {
            csvContent += '"' + c.branchCode + '","' + 
                          c.branchName + '","' + 
                          c.clientName.replace('"', '""') + '","' + 
                          c.personType + '","' + 
                          c.idType + '","' + 
                          c.idNumber + '","' + 
                          c.missingFieldsPLA.replace('"', '""') + '","' + 
                          c.contactWarnings.replace('"', '""') + '","' + 
                          c.recordUrl + '"\n';
        }

        Messaging.EmailFileAttachment attachment = new Messaging.EmailFileAttachment();
        attachment.setFileName('Informe_Consolidado_Sucursales_PLA_' + Datetime.now().format('yyyyMMdd') + '.csv');
        attachment.setBody(Blob.valueOf(csvContent));
        attachment.setContentType('text/csv');
        mail.setFileAttachments(new List<Messaging.EmailFileAttachment>{ attachment });

        String htmlBody = '<div style="font-family: Arial, sans-serif; color: #333333; line-height: 1.4;">' +
            '<h2 style="color: #003366;">Informe Consolidado de Clientes en Sucursales para Subsanación PLA</h2>' +
            '<p>Estimada Encargada General de Sucursales <b>(Laura Reynoso)</b>,</p>' +
            '<p>Se adjunta el reporte detallado con los <b>' + this.branchCases.size() + '</b> clientes radicados en usuarios virtuales de agencia que requieren actualización de datos obligatorios.</p>' +
            '<p>Puede abrir el archivo CSV adjunto para filtrar por sucursal y distribuir las listas operativas a cada oficina.</p>' +
            '<p style="font-size: 11px; color: #7f8c8d;">Generado automáticamente por el motor nocturno de integridad de datos PLA - Banco Vimenca FSC.</p>' +
            '</div>';

        mail.setHtmlBody(htmlBody);

        try {
            Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ mail }, false);
        } catch (Exception e) {
            System.debug('Error enviando informe consolidado a supervisión: ' + e.getMessage());
        }
    }
}
