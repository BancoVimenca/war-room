public with sharing class CaseRequiredDocumentsValidator {
    @TestVisible private static final String INITIAL_STATUS = 'Crear Solicitud';
    @TestVisible private static final String OUTCOME_DESESTIMADO = 'Desestimado';
    @TestVisible private static final String ERROR_MESSAGE =
        'No puedes avanzar de estado hasta que se adjunte toda la información necesaria\n' +
        '1.- Comprobante de Caso firmado\n' +
        '2.- Documento de Identidad del Cliente';
    @TestVisible private static final String ERROR_MESSAGE_ACTUALIZACION_DATOS =
        'No puedes avanzar de estado hasta que se adjunte toda la información necesaria\n' +
        '1.- Formulario de Actualización de Datos firmado\n' +
        '2.- Documento de Identidad del Cliente';
    @TestVisible private static final String ERROR_MESSAGE_INCLUSION_FIRMA_FOTO =
        'No puedes avanzar de estado hasta que se adjunte toda la información necesaria\n' +
        '1.- Copia de la cédula de identidad del titular, con la fotografía y la firma claramente visibles';
    @TestVisible private static final String ERROR_MESSAGE_CAMBIO_EJECUTIVO =
        'No puedes avanzar de estado hasta que se adjunte toda la información necesaria\n' +
        '1.- Correo de autorización del Director';

    private static final Integer REQUIRED_ATTACHMENT_COUNT = 2;
    @TestVisible private static final Integer REQUIRED_ATTACHMENT_COUNT_ACTUALIZACION_DATOS = 2;
    @TestVisible private static final Integer REQUIRED_ATTACHMENT_COUNT_INCLUSION_FIRMA_FOTO = 1;
    @TestVisible private static final Integer REQUIRED_ATTACHMENT_COUNT_CAMBIO_EJECUTIVO = 1;
    @TestVisible private static final String TYPE_ACTUALIZACION_DATOS = '002';
    @TestVisible private static final String SUBTIPO_ACTUALIZACION_DATOS = 'Actualización de datos';
    @TestVisible private static final String SUBTIPO_INCLUSION_FIRMA_FOTO = 'Inclusión Firma y Foto';
    @TestVisible private static final String TYPE_CAMBIO_EJECUTIVO = 'RS16';

    public static void validateStatusAdvance(
        List<Case> newCases,
        Map<Id, Case> oldMap,
        Set<Id> reclamacionRecordTypeIds,
        Set<Id> solicitudRecordTypeIds
    ) {
        if (newCases == null || newCases.isEmpty() || oldMap == null || oldMap.isEmpty()) {
            return;
        }

        Set<Id> supportedRecordTypeIds = new Set<Id>();
        if (reclamacionRecordTypeIds != null) {
            supportedRecordTypeIds.addAll(reclamacionRecordTypeIds);
        }
        if (solicitudRecordTypeIds != null) {
            supportedRecordTypeIds.addAll(solicitudRecordTypeIds);
        }

        Set<Id> casesToValidate = new Set<Id>();
        for (Case currentCase : newCases) {
            if (
                currentCase.Type == 'AS03' ||
                currentCase.Type == 'AS04' ||
                currentCase.Type == 'AS02' ||
                currentCase.Type == 'Reporte Tarjeta robada/extraviada' ||
                (currentCase.Type != null && currentCase.Type.equalsIgnoreCase('Estado de cuenta'))
            ) {
                continue;
            }
            Case oldCase = oldMap.get(currentCase.Id);
            Boolean isDesestimado =
                String.isNotBlank(currentCase.CAS_Motivo_de_Rechazo__c) &&
                currentCase.CAS_Motivo_de_Rechazo__c.equalsIgnoreCase(OUTCOME_DESESTIMADO);
            if (
                oldCase != null &&
                !isDesestimado &&
                supportedRecordTypeIds.contains(currentCase.RecordTypeId) &&
                oldCase.Status == INITIAL_STATUS &&
                currentCase.Status != INITIAL_STATUS
            ) {
                casesToValidate.add(currentCase.Id);
            }
        }

        if (casesToValidate.isEmpty()) {
            return;
        }

        Map<Id, Integer> attachmentCountByCaseId = new Map<Id, Integer>();
        for (ContentDocumentLink link : [
            SELECT LinkedEntityId
            FROM ContentDocumentLink
            WHERE LinkedEntityId IN :casesToValidate
        ]) {
            Integer currentCount = attachmentCountByCaseId.containsKey(link.LinkedEntityId)
                ? attachmentCountByCaseId.get(link.LinkedEntityId)
                : 0;
            attachmentCountByCaseId.put(link.LinkedEntityId, currentCount + 1);
        }

        for (Case currentCase : newCases) {
            if (!casesToValidate.contains(currentCase.Id)) {
                continue;
            }
            Integer attachmentCount = attachmentCountByCaseId.containsKey(currentCase.Id)
                ? attachmentCountByCaseId.get(currentCase.Id)
                : 0;
            if (isInclusionFirmaFoto(currentCase)) {
                if (attachmentCount < REQUIRED_ATTACHMENT_COUNT_INCLUSION_FIRMA_FOTO) {
                    currentCase.addError(ERROR_MESSAGE_INCLUSION_FIRMA_FOTO);
                }
            } else if (isActualizacionDatos(currentCase)) {
                if (attachmentCount < REQUIRED_ATTACHMENT_COUNT_ACTUALIZACION_DATOS) {
                    currentCase.addError(ERROR_MESSAGE_ACTUALIZACION_DATOS);
                }
            } else if (isCambioEjecutivo(currentCase)) {
                if (attachmentCount < REQUIRED_ATTACHMENT_COUNT_CAMBIO_EJECUTIVO) {
                    currentCase.addError(ERROR_MESSAGE_CAMBIO_EJECUTIVO);
                }
            } else if (attachmentCount < REQUIRED_ATTACHMENT_COUNT) {
                currentCase.addError(ERROR_MESSAGE);
            }
        }
    }

    private static Boolean isInclusionFirmaFoto(Case currentCase) {
        return currentCase.Type == TYPE_ACTUALIZACION_DATOS &&
            currentCase.CAS_Subtipo__c != null &&
            currentCase.CAS_Subtipo__c.trim().equalsIgnoreCase(SUBTIPO_INCLUSION_FIRMA_FOTO);
    }

    private static Boolean isActualizacionDatos(Case currentCase) {
        return currentCase.Type == TYPE_ACTUALIZACION_DATOS &&
            currentCase.CAS_Subtipo__c != null &&
            currentCase.CAS_Subtipo__c.trim().equalsIgnoreCase(SUBTIPO_ACTUALIZACION_DATOS);
    }

    private static Boolean isCambioEjecutivo(Case currentCase) {
        return currentCase.Type == TYPE_CAMBIO_EJECUTIVO;
    }
}
