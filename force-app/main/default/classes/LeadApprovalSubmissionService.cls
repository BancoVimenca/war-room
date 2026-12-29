/**
 * @description Servicio Apex para validar y gestionar el envío formal a aprobación de PLA y Legal en Leads.
 *              Utilizado por la acción rápida 'Enviar a Aprobación (PLA / Legal)'.
 */
public with sharing class LeadApprovalSubmissionService {

    public class SubmissionValidationResult {
        @AuraEnabled public Boolean isSuccess;
        @AuraEnabled public String message;
        @AuraEnabled public Boolean canSubmit;
        @AuraEnabled public List<String> pendingRequirements;
    }

    private static final String PROCESS_NAME_PLA_LEGAL = 'Aprobacion_de_Candidatos_por_Legal';
    private static final String PROCESS_NAME_LEGAL_ONLY = 'PA_Flujo_Aprobacion_LEAD';
    private static final String SUBESTADO_VALIDACION_LEGAL = 'EN VALIDACION POR LEGAL';

    @TestVisible
    private static Boolean mockRequiredDocsCheckForTests = null;
    @TestVisible
    private static Boolean mockIsConvertedForTests = null;
    @TestVisible
    private static Boolean mockHasEditAccessForTests = null;
    @TestVisible
    private static Boolean mockKpiAndParticipantsForTests = null;

    /**
     * Valida si un Lead es apto para ser enviado al proceso formal de aprobación PLA/Legal.
     */
    @AuraEnabled(cacheable=false)
    public static SubmissionValidationResult validateEligibility(Id leadId) {
        SubmissionValidationResult result = new SubmissionValidationResult();
        result.pendingRequirements = new List<String>();

        if (leadId == null) {
            result.isSuccess = false;
            result.canSubmit = false;
            result.message = 'Identificador de Lead no proporcionado.';
            return result;
        }

        List<Lead> leads = [
            SELECT Id, Name, Status, IsConverted, RecordType.DeveloperName, OwnerId,
                   LEA_PLA_Aprobado_Historico__c, LEA_SubEstado__c,
                   LEA_RNC__c, LEA_Nombre_Corto_Comercial__c,
                   LEA_Tipo_Cliente_PJ__c, LEA_Actividad_Economica__c,
                   LEA_Validacion_Vias_de_Contacto__c,
                   LEA_Validacion_Direcciones__c,
                   LEA_Validacion_Referencias__c
            FROM Lead
            WHERE Id = :leadId
            LIMIT 1
        ];

        if (leads.isEmpty()) {
            result.isSuccess = false;
            result.canSubmit = false;
            result.message = 'No se encontró el candidato especificado.';
            return result;
        }

        // 0. Validar permisos de edición del usuario actual sobre el Lead
        Boolean hasEditAccess = true;
        if (mockHasEditAccessForTests != null) {
            hasEditAccess = mockHasEditAccessForTests;
        } else {
            List<UserRecordAccess> accessList = [
                SELECT RecordId, HasEditAccess
                FROM UserRecordAccess
                WHERE UserId = :UserInfo.getUserId()
                AND RecordId = :leadId
                LIMIT 1
            ];
            hasEditAccess = !accessList.isEmpty() && accessList[0].HasEditAccess;
        }

        if (!hasEditAccess) {
            result.isSuccess = false;
            result.canSubmit = false;
            result.message = 'No tiene autorización para enviar este lead a validación legal. Se requieren permisos de edición sobre el registro.';
            return result;
        }

        Lead candidate = leads[0];
        Boolean isConverted = (mockIsConvertedForTests != null) ? mockIsConvertedForTests : candidate.IsConverted;

        if (isConverted) {
            result.isSuccess = false;
            result.canSubmit = false;
            result.message = 'El candidato ya ha sido convertido.';
            return result;
        }

        // Validación Persona Física / Natural: No requiere ni permite envío a validación formal de Legal
        String leadRtDev = (candidate.RecordType != null) ? candidate.RecordType.DeveloperName : null;
        if (leadRtDev != null && (leadRtDev == 'Candidato_Persona_Fisica' || leadRtDev == 'Candidato_Persona_Natural')) {
            result.isSuccess = false;
            result.canSubmit = false;
            result.message = 'Los prospectos Persona Física no requieren aprobación formal de Legal ni PLA.';
            return result;
        }

        // 1. Validar que no tenga ya un proceso de aprobación pendiente
        List<ProcessInstance> pendingInstances = [
            SELECT Id, Status, ProcessDefinition.Name
            FROM ProcessInstance
            WHERE TargetObjectId = :leadId
            AND Status = 'Pending'
            LIMIT 1
        ];

        if (!pendingInstances.isEmpty()) {
            result.isSuccess = false;
            result.canSubmit = false;
            result.message = 'El candidato ya cuenta con un proceso de aprobación en curso (' +
                pendingInstances[0].ProcessDefinition.Name + ').';
            return result;
        }

        // 2. Si ya está aprobado
        if (candidate.Status == 'Aprobado') {
            result.isSuccess = true;
            result.canSubmit = false;
            result.message = 'El candidato ya fue aprobado formalmente por Legal y PLA. Puede proceder con la conversión.';
            return result;
        }

        // 3. Validar carga de documentos obligatorios
        Boolean hasRequiredDocs = (mockRequiredDocsCheckForTests != null)
            ? mockRequiredDocsCheckForTests
            : LeadDocumentsController.hasAllRequiredDocumentsUploaded(leadId);
        if (!hasRequiredDocs) {
            result.pendingRequirements.add('Faltan documentos obligatorios por cargar en la pestaña Documentos.');
        }

        // 4. Validar indicadores de KPI Cumplimiento del Lead (Vías de Contacto, Direcciones, Referencias) y al menos 1 Participante
        if (mockKpiAndParticipantsForTests != true) {
            if (candidate.LEA_Validacion_Vias_de_Contacto__c == null || !candidate.LEA_Validacion_Vias_de_Contacto__c.equalsIgnoreCase('true')) {
                result.pendingRequirements.add('Debe registrar al menos una vía de contacto (pestaña Medios De Contacto).');
            }
            if (candidate.LEA_Validacion_Direcciones__c == null || !candidate.LEA_Validacion_Direcciones__c.equalsIgnoreCase('true')) {
                result.pendingRequirements.add('Debe registrar la dirección empresarial (pestaña Dirección Empresarial).');
            }
            if (candidate.LEA_Validacion_Referencias__c == null || !candidate.LEA_Validacion_Referencias__c.equalsIgnoreCase('true')) {
                result.pendingRequirements.add('Debe registrar al menos una referencia (pestaña Referencias).');
            }

            Integer participantCount = [
                SELECT COUNT()
                FROM Participante__c
                WHERE PAR_Candidato__c = :leadId
            ];
            if (participantCount == 0) {
                result.pendingRequirements.add('Debe registrar al menos un participante (pestaña Participantes).');
            }
        }

        if (!result.pendingRequirements.isEmpty()) {
            result.isSuccess = false;
            result.canSubmit = false;
            result.message = 'No se puede enviar a aprobación: Existen requisitos pendientes.';
            return result;
        }

        Boolean skipPlaToLegal = (candidate.LEA_PLA_Aprobado_Historico__c == true ||
            candidate.LEA_SubEstado__c == SUBESTADO_VALIDACION_LEGAL);
        result.isSuccess = true;
        result.canSubmit = true;
        result.message = skipPlaToLegal
            ? 'El candidato ya cuenta con aprobación previa de PLA y será enviado directamente a validación de Legal.'
            : 'El candidato cumple con todos los requisitos para ser enviado a aprobación formal de PLA y Legal.';
        return result;
    }

    /**
     * Ejecuta el envío formal a aprobación del Lead hacia PLA / Legal.
     * Si PLA ya aprobó históricamente (LEA_PLA_Aprobado_Historico__c == true),
     * enruta directamente a Legal (PA_Flujo_Aprobacion_LEAD) sin retroceder a PLA.
     */
    @AuraEnabled
    public static SubmissionValidationResult submitToApproval(Id leadId, String comments) {
        SubmissionValidationResult validation = validateEligibility(leadId);
        if (!validation.canSubmit) {
            return validation;
        }

        Lead candidate = [
            SELECT Id, OwnerId, Status, LEA_SubEstado__c, LEA_PLA_Aprobado_Historico__c
            FROM Lead
            WHERE Id = :leadId
            LIMIT 1
        ];

        Boolean skipPlaToLegal = (candidate.LEA_PLA_Aprobado_Historico__c == true ||
            candidate.LEA_SubEstado__c == SUBESTADO_VALIDACION_LEGAL);
        String targetProcessName = skipPlaToLegal ? PROCESS_NAME_LEGAL_ONLY : PROCESS_NAME_PLA_LEGAL;

        SubmissionValidationResult result = new SubmissionValidationResult();
        try {
            if (skipPlaToLegal && (candidate.LEA_SubEstado__c != SUBESTADO_VALIDACION_LEGAL || candidate.Status == 'Rechazado')) {
                Lead leadToPrepare = new Lead(
                    Id = candidate.Id,
                    LEA_SubEstado__c = SUBESTADO_VALIDACION_LEGAL
                );
                if (candidate.Status == 'Rechazado') {
                    leadToPrepare.Status = 'Validado';
                }
                update leadToPrepare;
            }

            Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
            req.setObjectId(leadId);
            req.setProcessDefinitionNameOrId(targetProcessName);

            // Si el propietario es un usuario, se remite bajo su ID para cumplir la regla de submitter del proceso
            Id submitterId = UserInfo.getUserId();
            if (candidate.OwnerId != null && String.valueOf(candidate.OwnerId).startsWith('005')) {
                submitterId = candidate.OwnerId;
            }
            req.setSubmitterId(submitterId);
            req.setSkipEntryCriteria(true);

            String submitterNotes = 'Enviado por: ' + UserInfo.getName();
            String defaultComment = skipPlaToLegal
                ? 'Enviado directamente a revisión de Legal (PLA aprobado previamente).'
                : 'Enviado formalmente a revisión de PLA y Formalización/Legal.';
            String fullComments = String.isNotBlank(comments)
                ? (skipPlaToLegal ? comments + ' [Directo a Legal - PLA aprobado previamente] (' + submitterNotes + ')' : comments + ' (' + submitterNotes + ')')
                : defaultComment + ' (' + submitterNotes + ')';
            req.setComments(fullComments);

            Approval.ProcessResult approvalResult = Approval.process(req);
            if (approvalResult.isSuccess()) {
                // Reseteo de observaciones legales en todos los documentos del candidato al reiniciar el proceso
                try {
                    List<Documentacion_Legal__c> docsToReset = [
                        SELECT Id, DOC_Comentarios_Legal__c, DOC_Sub_Estado__c, DOC_Estado__c
                        FROM Documentacion_Legal__c
                        WHERE DOC_Candidato__c = :leadId
                    ];
                    List<Documentacion_Legal__c> docsUpdated = new List<Documentacion_Legal__c>();
                    for (Documentacion_Legal__c d : docsToReset) {
                        Boolean changed = false;
                        if (d.DOC_Comentarios_Legal__c != null) {
                            d.DOC_Comentarios_Legal__c = null;
                            changed = true;
                        }
                        if (d.DOC_Sub_Estado__c != null && d.DOC_Sub_Estado__c == 'OTROS') {
                            d.DOC_Sub_Estado__c = null;
                            changed = true;
                        }
                        if (d.DOC_Estado__c == 'DEVUELTO') {
                            d.DOC_Estado__c = 'EN REVISION LEGAL';
                            changed = true;
                        }
                        if (changed) {
                            docsUpdated.add(d);
                        }
                    }
                    if (!docsUpdated.isEmpty()) {
                        update docsUpdated;
                    }
                } catch (Exception exDocsReset) {
                    System.debug(LoggingLevel.WARN, 'Reseteo de observaciones en documentos del lead omitido: ' + exDocsReset.getMessage());
                }

                // Auto-asignación equitativa a abogada operativa legal (Ana / Cinthia) por balanceo de carga
                try {
                    LegalWorkloadAssignmentService.assignLeadByWorkload(leadId);
                } catch (Exception exAssign) {
                    System.debug(LoggingLevel.WARN, 'Auto-asignación de abogado para lead omitida: ' + exAssign.getMessage());
                }

                result.isSuccess = true;
                result.canSubmit = false;
                result.message = skipPlaToLegal
                    ? 'El candidato ha sido enviado directamente a revisión de Legal (PLA aprobado previamente).'
                    : 'El candidato ha sido enviado exitosamente al circuito de aprobación de PLA y Legal.';
            } else {
                result.isSuccess = false;
                result.canSubmit = true;
                result.message = 'No se pudo iniciar el proceso de aprobación: ' + approvalResult.getErrors();
            }
        } catch (Exception e) {
            result.isSuccess = false;
            result.canSubmit = false;
            result.message = 'Error al enviar a aprobación: ' + e.getMessage();
        }

        return result;
    }
}