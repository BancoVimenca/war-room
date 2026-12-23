@IsTest
private class CaseRequiredDocumentsValidatorTest {

    private static Case createCase() {
        Case testCase = new Case(
            Subject = 'Validación de documentos requeridos',
            Status = 'New',
            Origin = 'Phone'
        );
        insert testCase;
        return [SELECT Id, RecordTypeId, Status FROM Case WHERE Id = :testCase.Id];
    }

    private static void attachFile(Id caseId, String title) {
        insert new ContentVersion(
            Title = title,
            PathOnClient = title + '.pdf',
            VersionData = Blob.valueOf('contenido de prueba'),
            FirstPublishLocationId = caseId
        );
    }

    private static Case caseLeavingInitialStatus(Case storedCase) {
        return new Case(
            Id = storedCase.Id,
            RecordTypeId = storedCase.RecordTypeId,
            Status = 'En proceso'
        );
    }

    private static Map<Id, Case> initialStatusMap(Case storedCase) {
        return new Map<Id, Case>{
            storedCase.Id => new Case(
                Id = storedCase.Id,
                RecordTypeId = storedCase.RecordTypeId,
                Status = CaseRequiredDocumentsValidator.INITIAL_STATUS
            )
        };
    }

    private static void validate(Case currentCase, Case storedCase) {
        CaseRequiredDocumentsValidator.validateStatusAdvance(
            new List<Case>{ currentCase },
            initialStatusMap(storedCase),
            new Set<Id>(),
            new Set<Id>{ storedCase.RecordTypeId }
        );
    }

    @IsTest
    static void blocksAdvanceWhenBothDocumentsAreMissing() {
        Case storedCase = createCase();
        Case currentCase = caseLeavingInitialStatus(storedCase);

        Test.startTest();
        validate(currentCase, storedCase);
        Test.stopTest();

        System.assert(currentCase.hasErrors(), 'Debe bloquear el cambio sin documentos.');
        System.assertEquals(
            CaseRequiredDocumentsValidator.ERROR_MESSAGE,
            currentCase.getErrors()[0].getMessage()
        );
    }

    @IsTest
    static void blocksAdvanceWhenOnlyOneDocumentExists() {
        Case storedCase = createCase();
        attachFile(storedCase.Id, 'Documento cualquiera');
        Case currentCase = caseLeavingInitialStatus(storedCase);

        Test.startTest();
        validate(currentCase, storedCase);
        Test.stopTest();

        System.assert(currentCase.hasErrors(), 'Debe exigir al menos dos documentos adjuntos.');
    }

    @IsTest
    static void allowsAdvanceWhenBothDocumentsExist() {
        Case storedCase = createCase();
        attachFile(storedCase.Id, 'Archivo uno');
        attachFile(storedCase.Id, 'Archivo dos');
        attachFile(storedCase.Id, 'Archivo tres');
        Case currentCase = caseLeavingInitialStatus(storedCase);

        Test.startTest();
        validate(currentCase, storedCase);
        Test.stopTest();

        System.assert(!currentCase.hasErrors(), 'Debe permitir avanzar con ambos documentos.');
    }

    private static Case actualizacionDatosLeavingInitialStatus(Case storedCase) {
        Case currentCase = caseLeavingInitialStatus(storedCase);
        currentCase.Type = CaseRequiredDocumentsValidator.TYPE_ACTUALIZACION_DATOS;
        currentCase.CAS_Subtipo__c = CaseRequiredDocumentsValidator.SUBTIPO_ACTUALIZACION_DATOS;
        return currentCase;
    }

    @IsTest
    static void blocksActualizacionDatosWithOneDocument() {
        Case storedCase = createCase();
        attachFile(storedCase.Id, 'Archivo uno');
        Case currentCase = actualizacionDatosLeavingInitialStatus(storedCase);

        Test.startTest();
        validate(currentCase, storedCase);
        Test.stopTest();

        System.assert(currentCase.hasErrors(), 'Actualización de Datos debe exigir al menos dos documentos.');
        System.assertEquals(
            CaseRequiredDocumentsValidator.ERROR_MESSAGE_ACTUALIZACION_DATOS,
            currentCase.getErrors()[0].getMessage()
        );
    }

    @IsTest
    static void allowsActualizacionDatosWithTwoDocuments() {
        Case storedCase = createCase();
        attachFile(storedCase.Id, 'Archivo uno');
        attachFile(storedCase.Id, 'Archivo dos');
        Case currentCase = actualizacionDatosLeavingInitialStatus(storedCase);

        Test.startTest();
        validate(currentCase, storedCase);
        Test.stopTest();

        System.assert(!currentCase.hasErrors(), 'Debe permitir avanzar con dos documentos.');
    }

    private static Case cambioEjecutivoLeavingInitialStatus(Case storedCase) {
        Case currentCase = caseLeavingInitialStatus(storedCase);
        currentCase.Type = CaseRequiredDocumentsValidator.TYPE_CAMBIO_EJECUTIVO;
        return currentCase;
    }

    @IsTest
    static void blocksCambioEjecutivoWhenDocumentIsMissing() {
        Case storedCase = createCase();
        Case currentCase = cambioEjecutivoLeavingInitialStatus(storedCase);

        Test.startTest();
        validate(currentCase, storedCase);
        Test.stopTest();

        System.assert(currentCase.hasErrors(), 'Cambio de Ejecutivo debe exigir al menos un documento.');
        System.assertEquals(
            CaseRequiredDocumentsValidator.ERROR_MESSAGE_CAMBIO_EJECUTIVO,
            currentCase.getErrors()[0].getMessage()
        );
    }

    @IsTest
    static void allowsCambioEjecutivoWithSingleDocument() {
        Case storedCase = createCase();
        attachFile(storedCase.Id, 'Correo de autorizacion');
        Case currentCase = cambioEjecutivoLeavingInitialStatus(storedCase);

        Test.startTest();
        validate(currentCase, storedCase);
        Test.stopTest();

        System.assert(!currentCase.hasErrors(), 'Cambio de Ejecutivo debe permitir avanzar con un solo documento.');
    }

    @IsTest
    static void allowsAdvanceWhenDesestimadoWithoutDocuments() {
        Case storedCase = createCase();
        Case currentCase = caseLeavingInitialStatus(storedCase);
        currentCase.CAS_Motivo_de_Rechazo__c = CaseRequiredDocumentsValidator.OUTCOME_DESESTIMADO;

        Test.startTest();
        validate(currentCase, storedCase);
        Test.stopTest();

        System.assert(!currentCase.hasErrors(), 'Debe permitir avanzar si el motivo de rechazo es Desestimado sin requerir documentos.');
    }

    @IsTest
    static void ignoresUpdatesThatDoNotLeaveInitialStatus() {
        Case storedCase = createCase();
        Case currentCase = new Case(
            Id = storedCase.Id,
            RecordTypeId = storedCase.RecordTypeId,
            Status = CaseRequiredDocumentsValidator.INITIAL_STATUS
        );

        Test.startTest();
        validate(currentCase, storedCase);
        Test.stopTest();

        System.assert(!currentCase.hasErrors(), 'No debe validar mientras permanezca en el estado inicial.');
    }
}