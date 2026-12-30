@IsTest
private class FSC_ContratoPDFQueueableTest {
	@TestSetup
	static void setupData() {
		FSC_ExcepcionTestDataFactory.createAccount('Contrato PDF 1028', true);
	}

	private static ResidentialLoanApplication application(String typeName, Boolean retainStage) {
		FSC_CreditPolicyGuard.bypassInTests = true;
		Account account = [SELECT Id FROM Account LIMIT 1];
		ResidentialLoanApplication result = FSC_ExcepcionTestDataFactory.createSolicitud(
			account.Id,
			'Contrato ' + typeName,
			retainStage ? FSC_DocumentoLegalService.ETAPA : 'Generación de contrato',
			100000,
			false
		);
		result.RecordTypeId = ResidentialLoanApplication.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
			.getRecordTypeInfosByDeveloperName()
			.get(typeName)
			.getRecordTypeId();
		result.FSC_Tipo_de_Garantia__c = 'Sin Garantía';
		result.FSC_Moneda__c = '1';
		result.FSC_Pagares_y_Plantillas_Generados__c = retainStage;
		insert result;
		return result;
	}

	private static void addCertificate(Id applicationId) {
		insert new FSC_Garantia__c(
			Name = 'Certificado para pignoración',
			FSC_Residential_Loan_Application__c = applicationId,
			FSC_Clase_de_Garantia__c = 'CERTIFICADOS DEPOSITOS BANCO VIMENCA',
			FSC_Tipo_de_Garantia__c = 'Certificado de depósito'
		);
	}

	private static ContentVersion generatedDocument(Id applicationId) {
		List<ContentDocumentLink> links = [SELECT ContentDocumentId FROM ContentDocumentLink WHERE LinkedEntityId = :applicationId];
		Assert.areEqual(1, links.size(), 'Debe crear exactamente un documento en la solicitud.');
		return [
			SELECT Title, FSC_ContenidoLegal__c, FSC_EnviarDocumento__c
			FROM ContentVersion
			WHERE ContentDocumentId = :links[0].ContentDocumentId AND IsLatest = TRUE
		];
	}

	@IsTest
	static void generatesContractAndAdvancesOnlyAfterSavingFile() {
		ResidentialLoanApplication loan = application('FSC_Solicitud_Credito_PYME', false);
		Test.startTest();
		System.enqueueJob(new FSC_GenerarContratoPDFQueueable(new List<Id>{ loan.Id }));
		Test.stopTest();
		ResidentialLoanApplication generated = [
			SELECT FSC_Subestado__c, FSC_Contrato_Generado__c, FSC_Fecha_Contrato__c
			FROM ResidentialLoanApplication
			WHERE Id = :loan.Id
		];
		Assert.areEqual('Gestionar firmas', generated.FSC_Subestado__c, 'Debe avanzar al guardar el contrato.');
		Assert.isTrue(generated.FSC_Contrato_Generado__c, 'Debe marcar el contrato generado.');
		Assert.areEqual(Date.today(), generated.FSC_Fecha_Contrato__c, 'Debe completar la fecha del contrato.');
		Assert.isTrue(generatedDocument(loan.Id).FSC_EnviarDocumento__c, 'Debe preparar el archivo para firma.');
	}

	@IsTest
	static void manualContractPreservesReviewStageAndSelectedDate() {
		ResidentialLoanApplication loan = application('FSC_Solicitud_Credito_PYME', true);
		Date contractDate = Date.today().addDays(-3);
		update new ResidentialLoanApplication(Id = loan.Id, FSC_Fecha_Contrato__c = contractDate);
		Test.startTest();
		System.enqueueJob(new FSC_GenerarContratoPDFQueueable(new List<Id>{ loan.Id }, true));
		Test.stopTest();
		ResidentialLoanApplication generated = [
			SELECT FSC_Subestado__c, FSC_Contrato_Generado__c, FSC_Fecha_Contrato__c
			FROM ResidentialLoanApplication
			WHERE Id = :loan.Id
		];
		Assert.areEqual(FSC_DocumentoLegalService.ETAPA, generated.FSC_Subestado__c, 'La generación manual debe conservar revisión.');
		Assert.areEqual(contractDate, generated.FSC_Fecha_Contrato__c, 'Debe respetar la fecha seleccionada.');
		Assert.isTrue(generated.FSC_Contrato_Generado__c, 'Debe generar el contrato.');
		Map<String, Object> source = (Map<String, Object>) JSON.deserializeUntyped(generatedDocument(loan.Id).FSC_ContenidoLegal__c);
		Assert.areEqual(FSC_DocumentoLegalService.CONTRATO, source.get('tipo'), 'Debe conservar la fuente legal del contrato.');
	}

	@IsTest
	static void certificateOwnedByBorrowerGeneratesPignoration() {
		ResidentialLoanApplication loan = application('FSC_Solicitud_Credito_Consumo', true);
		addCertificate(loan.Id);
		Test.startTest();
		System.enqueueJob(new FSC_GenerarContratoPDFQueueable(new List<Id>{ loan.Id }, true));
		Test.stopTest();
		ContentVersion file = generatedDocument(loan.Id);
		Assert.isTrue(file.Title.contains('OTORGADO AL DUENO DEL CD'), 'Debe usar el modelo para el titular del préstamo.');
		Assert.isTrue(
			[SELECT FSC_Pignoracion_Generada__c FROM ResidentialLoanApplication WHERE Id = :loan.Id].FSC_Pignoracion_Generada__c,
			'Debe marcar la pignoración generada.'
		);
	}

	@IsTest
	static void certificateOwnedByThirdPartyUsesDistinctModel() {
		ResidentialLoanApplication loan = application('FSC_Solicitud_Credito_Consumo', false);
		update new ResidentialLoanApplication(Id = loan.Id, FSC_Relacion_Propietario_CD__c = 'Persona distinta');
		addCertificate(loan.Id);
		Test.startTest();
		System.enqueueJob(new FSC_GenerarContratoPDFQueueable(new List<Id>{ loan.Id }));
		Test.stopTest();
		Assert.isTrue(generatedDocument(loan.Id).Title.contains('PERSONA DISTINTA AL DUENO DEL CD'), 'Debe seleccionar el modelo de tercero.');
		Assert.areEqual(
			'Gestionar firmas',
			[SELECT FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :loan.Id].FSC_Subestado__c,
			'Debe avanzar después de guardar la pignoración.'
		);
	}

	@IsTest
	static void alreadyGeneratedPignorationIsNotDuplicated() {
		ResidentialLoanApplication loan = application('FSC_Solicitud_Credito_Consumo', true);
		addCertificate(loan.Id);
		update new ResidentialLoanApplication(Id = loan.Id, FSC_Pignoracion_Generada__c = true);
		Test.startTest();
		new FSC_GenerarContratoPDFQueueable(new List<Id>{ loan.Id }, true).execute(null);
		Test.stopTest();
		Assert.areEqual(0, [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :loan.Id], 'No debe volver a generar la pignoración.');
		Assert.areEqual(
			FSC_DocumentoLegalService.ETAPA,
			[SELECT FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :loan.Id].FSC_Subestado__c,
			'Debe conservar la revisión manual.'
		);
	}

	@IsTest
	static void alreadyGeneratedContractIsNotDuplicated() {
		ResidentialLoanApplication loan = application('FSC_Solicitud_Credito_PYME', true);
		update new ResidentialLoanApplication(Id = loan.Id, FSC_Contrato_Generado__c = true);
		Test.startTest();
		new FSC_GenerarContratoPDFQueueable(new List<Id>{ loan.Id }, true).execute(null);
		Test.stopTest();
		Assert.areEqual(0, [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :loan.Id], 'No debe volver a generar el contrato.');
	}

	@IsTest
	static void notarialWithoutContractExceptionCreatesNoContract() {
		ResidentialLoanApplication loan = application('FSC_Solicitud_Credito_PYME', true);
		update new ResidentialLoanApplication(Id = loan.Id, FSC_RequiereContratoPagareNotarial__c = true);
		Test.startTest();
		new FSC_GenerarContratoPDFQueueable(new List<Id>{ loan.Id }, true).execute(null);
		Test.stopTest();
		Assert.areEqual(
			0,
			[SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :loan.Id],
			'El notarial sin excepción no debe generar contrato.'
		);
		Assert.areEqual(
			FSC_DocumentoLegalService.ETAPA,
			[SELECT FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :loan.Id].FSC_Subestado__c,
			'No debe saltar la revisión manual.'
		);
	}

	@IsTest
	static void manualSimpleNoteHasNoAdditionalContract() {
		ResidentialLoanApplication loan = application('FSC_Solicitud_Credito_Consumo', true);
		Test.startTest();
		new FSC_GenerarContratoPDFQueueable(new List<Id>{ loan.Id }, true).execute(null);
		Test.stopTest();
		Assert.areEqual(
			0,
			[SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :loan.Id],
			'El simple ya generado no necesita contrato adicional.'
		);
	}

	@IsTest
	static void manualGenerationWaitsForPromissoryNote() {
		ResidentialLoanApplication loan = application('FSC_Solicitud_Credito_PYME', true);
		update new ResidentialLoanApplication(Id = loan.Id, FSC_Pagares_y_Plantillas_Generados__c = false);
		Test.startTest();
		new FSC_GenerarContratoPDFQueueable(new List<Id>{ loan.Id }, true).execute(null);
		Test.stopTest();
		Assert.areEqual(0, [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :loan.Id], 'Debe esperar la generación del pagaré.');
	}

	@IsTest
	static void completedSimpleNoteAdvancesWithoutCreatingDuplicate() {
		ResidentialLoanApplication loan = application('FSC_Solicitud_Credito_Consumo', false);
		update new ResidentialLoanApplication(Id = loan.Id, FSC_Pagares_y_Plantillas_Generados__c = true);
		Test.startTest();
		new FSC_GenerarContratoPDFQueueable(new List<Id>{ loan.Id }).execute(null);
		Test.stopTest();
		Assert.areEqual(0, [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :loan.Id], 'No debe duplicar un pagaré ya generado.');
		Assert.areEqual(
			'Gestionar firmas',
			[SELECT FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :loan.Id].FSC_Subestado__c,
			'Debe completar el avance de un pagaré ya generado.'
		);
	}

	@IsTest
	static void invalidCurrencyKeepsContractPendingAndLogsFailure() {
		ResidentialLoanApplication loan = application('FSC_Solicitud_Credito_PYME', true);
		update new ResidentialLoanApplication(Id = loan.Id, FSC_Moneda__c = null, FSC_LogErrores__c = 'Error anterior');
		Test.startTest();
		new FSC_GenerarContratoPDFQueueable(new List<Id>{ loan.Id }, true).execute(null);
		Test.stopTest();
		ResidentialLoanApplication failed = [
			SELECT FSC_Subestado__c, FSC_Contrato_Generado__c, FSC_LogErrores__c
			FROM ResidentialLoanApplication
			WHERE Id = :loan.Id
		];
		Assert.isFalse(failed.FSC_Contrato_Generado__c, 'No debe marcar un contrato fallido como generado.');
		Assert.areEqual(FSC_DocumentoLegalService.ETAPA, failed.FSC_Subestado__c, 'Debe conservar la etapa pendiente.');
		Assert.isTrue(failed.FSC_LogErrores__c.contains('Error anterior'), 'Debe conservar el error anterior.');
		Assert.isTrue(failed.FSC_LogErrores__c.contains('Error generando documento PDF'), 'Debe registrar el fallo de configuración.');
	}
}