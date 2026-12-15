public without sharing class LeadCandidatePolicy {
    public static Boolean bypassValidation = false;

    public static Boolean canValidateLists(Lead candidate) {
        return candidate != null && (
            candidate.Status == 'Calificado' ||
            (candidate.LEA_TipoIdentificacion__c == 'Pasaporte' && candidate.Status == 'Iniciado')
        );
    }

    public static void validateConversion(List<Lead> candidates, Map<Id, Lead> oldMap) {
        if (bypassValidation) {
            return;
        }
        for (Lead candidate : candidates) {
            if (candidate.LEA_TipoIdentificacion__c != 'Cédula' &&
                candidate.LEA_TipoIdentificacion__c != 'Pasaporte') continue;
            Lead previous = oldMap.get(candidate.Id);
            if (previous == null || previous.IsConverted || !candidate.IsConverted) continue;
            if (previous.Status != 'Validado' && previous.Status != 'Aprobado') {
                candidate.addError('Para convertir el candidato debe estar en estado Validado o Aprobado.');
            }
            // Keep list approval independent from the PEP/FATCA passport exception.
            if (candidate.LEA_Resultado_Validacion__c != 'Aprobado') {
                candidate.addError('Para convertir el candidato, las listas de control deben estar aprobadas.');
            }
        }
    }

    private static final Set<String> PF_LEAD_RECORD_TYPES = new Set<String>{
        'Candidato_Persona_Natural', 'Prospecto_Persona_Natural_Masivo'
    };
    private static final Set<String> PJ_LEAD_RECORD_TYPES = new Set<String>{
        'Candidato_Persona_Juridica'
    };
    private static final Set<String> PJ_ACCOUNT_RECORD_TYPES = new Set<String>{
        'Personas_Juridicas'
    };

    public static void validateConversionTargetAccount(List<Lead> candidates, Map<Id, Lead> oldMap) {
        if (bypassValidation || candidates == null || oldMap == null) {
            return;
        }
        List<Lead> converting = new List<Lead>();
        Set<Id> convertedAccIds = new Set<Id>();
        for (Lead candidate : candidates) {
            if (candidate == null) continue;
            Lead previous = oldMap.get(candidate.Id);
            if (previous != null && !previous.IsConverted && candidate.IsConverted) {
                converting.add(candidate);
                if (candidate.ConvertedAccountId != null) {
                    convertedAccIds.add(candidate.ConvertedAccountId);
                }
            }
        }
        if (converting.isEmpty()) {
            return;
        }

        Map<Id, Schema.RecordTypeInfo> leadRtInfos = Lead.SObjectType.getDescribe().getRecordTypeInfosById();
        Map<Id, Account> accountsById = convertedAccIds.isEmpty()
            ? new Map<Id, Account>()
            : new Map<Id, Account>([
                SELECT Id, Name, IsPersonAccount, RecordType.DeveloperName
                FROM Account
                WHERE Id IN :convertedAccIds
            ]);

        for (Lead candidate : converting) {
            Schema.RecordTypeInfo rtInfo = candidate.RecordTypeId != null ? leadRtInfos.get(candidate.RecordTypeId) : null;
            String leadRt = rtInfo != null ? rtInfo.getDeveloperName() : null;
            Boolean isPF = leadRt != null && PF_LEAD_RECORD_TYPES.contains(leadRt);
            Boolean isPJ = leadRt != null && PJ_LEAD_RECORD_TYPES.contains(leadRt);

            if (!isPF && !isPJ) {
                candidate.addError('Solo se permite convertir candidatos de Persona Física o Persona Jurídica.');
                continue;
            }
            if (candidate.ConvertedAccountId == null || !accountsById.containsKey(candidate.ConvertedAccountId)) {
                candidate.addError('La conversión de candidato requiere una Cuenta destino válida de Persona Física o Persona Jurídica.');
                continue;
            }
            Account target = accountsById.get(candidate.ConvertedAccountId);
            String accRt = target.RecordType != null ? target.RecordType.DeveloperName : null;

            if (accRt == 'NoCustomer' || TechnicalAccountCleanupService.isTechnicalName(target.Name)) {
                candidate.addError('No está permitido convertir un candidato hacia una cuenta técnica (NoCustomer).');
            } else if (isPF && !(accRt == 'PersonAccount' || target.IsPersonAccount == true)) {
                candidate.addError('Un candidato de Persona Física solo puede convertirse a una Cuenta Persona Física (PersonAccount).');
            } else if (isPJ && (accRt == null || !PJ_ACCOUNT_RECORD_TYPES.contains(accRt))) {
                candidate.addError('Un candidato de Persona Jurídica solo puede convertirse a una Cuenta Persona Jurídica.');
            }
        }
    }

    public static final String TECH_APPROVAL_PROCESS = 'PA_Aprobacion_Tecnologia_LEAD';

    public static Boolean shouldSubmitTechApproval(String detail) {
        if (String.isBlank(detail)) {
            return true;
        }
        String lowerDetail = detail.toLowerCase();
        // Errores transaccionales o de límites internos de Salesforce no corresponden a fallos
        // de negocio de la integración externa ni de la cédula/RNC, por lo que no deben
        // derivar el prospecto a la cola de tecnología.
        if (lowerDetail.contains('solo puede calificarse si está en estado iniciado') ||
            lowerDetail.contains('ya se encuentra calificado') ||
            lowerDetail.contains('tipo de identificación') ||
            lowerDetail.contains('uncommitted work pending') ||
            lowerDetail.contains('callout after dml') ||
            lowerDetail.contains('limite') ||
            lowerDetail.contains('system.limitexception')) {
            return false;
        }
        return true;
    }

    public static void submitElectoralFailure(Id leadId, String detail) {
        if (!shouldSubmitTechApproval(detail)) {
            System.debug(LoggingLevel.WARN, 'LeadCandidatePolicy: Omite envio a Tecnologia por error transaccional de plataforma. Detalle=' + detail);
            return;
        }
        submitTechApprovalForLead(leadId, 'Padrón Electoral', detail);
    }

    public static void submitRncFailure(Id leadId, String detail) {
        if (!shouldSubmitTechApproval(detail)) {
            System.debug(LoggingLevel.WARN, 'LeadCandidatePolicy: Omite envio a Tecnologia por error transaccional de plataforma. Detalle=' + detail);
            return;
        }
        submitTechApprovalForLead(leadId, 'DGII / RNC', detail);
    }

    public static void submitTechApprovalForLead(Id leadId, String origenValidacion, String detail) {
        if (leadId == null) return;

        List<Lead> candidates = [
            SELECT Id, Status, IsConverted, OwnerId, LEA_TipoIdentificacion__c, LEA_Estado_Aprobacion_Tecnologia__c
            FROM Lead WHERE Id = :leadId
            LIMIT 1
        ];
        if (candidates.isEmpty()) return;
        Lead candidate = candidates[0];
        if (candidate.IsConverted || candidate.LEA_TipoIdentificacion__c == 'Pasaporte') return;

        List<ProcessInstance> pendingApprovals = [
            SELECT Id
            FROM ProcessInstance
            WHERE TargetObjectId = :leadId AND Status = 'Pending'
            LIMIT 1
        ];
        if (!pendingApprovals.isEmpty()) return;

        candidate.LEA_Estado_Aprobacion_Tecnologia__c = 'Pendiente';
        update candidate;

        Approval.ProcessSubmitRequest request = new Approval.ProcessSubmitRequest();
        request.setObjectId(leadId);
        request.setProcessDefinitionNameOrId(TECH_APPROVAL_PROCESS);
        request.setSkipEntryCriteria(true);
        request.setComments(
            'Enviado automáticamente a revisión por Tecnología tras fallo en validación con ' + origenValidacion +
            '. Detalle: ' + (String.isBlank(detail) ? 'Sin detalle.' : detail.left(900))
        );

        Approval.ProcessResult result = Approval.process(request);
        if (!result.isSuccess()) {
            throw new CandidateApprovalException('No fue posible derivar el candidato a la cola de Tecnología.');
        }
    }

    public class CandidateApprovalException extends Exception {}
}