@IsTest
private class FSC_DocumentacionContratosServiceTest {
	private static final String GENERATION = FSC_DocumentacionContratosService.SUBESTADO_GENERACION;
	private static final String DOCUMENTATION = FSC_DocumentacionContratosService.SUBESTADO_CARGA;

	@TestSetup
	static void setupData() {
		FSC_ExcepcionTestDataFactory.createAccount('Docs contratos 1028', true);
	}

	private static ResidentialLoanApplication application(String stage) {
		FSC_RoleAuthorizationService.testAdministratorPermission = false;
		FSC_RoleAuthorizationService.testPagaresPermission = true;
		Account account = [SELECT Id FROM Account LIMIT 1];
		ResidentialLoanApplication result = FSC_ExcepcionTestDataFactory.createSolicitud(account.Id, 'Documentación contratos', stage, 100000, false);
		result.RecordTypeId = ResidentialLoanApplication.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
			.getRecordTypeInfosByDeveloperName()
			.get('FSC_Solicitud_Credito_PYME')
			.getRecordTypeId();
		result.FSC_UsuarioPagaresYContratos__c = UserInfo.getUserId();
		result.FSC_Moneda__c = '1';
		insert result;
		return result;
	}

	private static FSC_ChecklistDocumentos__c catalogDocument() {
		FSC_ChecklistDocumentos__c document = new FSC_ChecklistDocumentos__c(
			FSC_TipoDeSolicitudDeCredito__c = 'Solicitud de crédito pyme',
			FSC_CategoriaDelDocumento__c = FSC_DocumentacionContratosService.CATEGORIA,
			FSC_NroDeDocumento__c = 1,
			FSC_NombreDelDocumento__c = 'Documento para contrato'
		);
		insert document;
		return document;
	}

	private static FSC_SolicitudDeCreditoYChecklistDeDocs__c documentRow(Id applicationId, Boolean notApplicable, String reviewStatus) {
		FSC_ChecklistDocumentos__c catalog = catalogDocument();
		FSC_SolicitudDeCreditoYChecklistDeDocs__c row = new FSC_SolicitudDeCreditoYChecklistDeDocs__c(
			FSC_SolicitudDeCredito__c = applicationId,
			FSC_Documento__c = catalog.Id,
			FSC_NoAplica__c = notApplicable,
			FSC_EstadoRevision__c = reviewStatus
		);
		insert row;
		return row;
	}

	private static void upload(Id parentId) {
		insert new ContentVersion(
			Title = 'Soporte contrato',
			PathOnClient = 'soporte.pdf',
			VersionData = Blob.valueOf('PDF de prueba'),
			FirstPublishLocationId = parentId
		);
	}

	@IsTest
	static void contextIdentifiesApprovedDocumentWithAttachment() {
		ResidentialLoanApplication loan = application(GENERATION);
		FSC_SolicitudDeCreditoYChecklistDeDocs__c row = documentRow(loan.Id, false, 'Aprobado');
		upload(row.Id);
		Test.startTest();
		Map<String, Object> context = FSC_DocumentacionContratosService.getContexto(loan.Id);
		FSC_DocumentacionContratosService.validarAccesoResponsable(loan.Id);
		FSC_DocumentacionContratosService.validarGeneracion(loan.Id);
		Test.stopTest();
		Assert.areEqual(true, context.get('puedeCargar'), 'El creador puede cargar documentación.');
		Assert.areEqual(true, context.get('puedeRevisar'), 'El responsable puede revisar documentación.');
		Assert.areEqual(true, context.get('documentosAprobados'), 'Un documento aprobado con archivo está completo.');
		Assert.areEqual(true, context.get('tieneCategoria'), 'Debe identificar la categoría configurada.');
	}

	@IsTest
	static void contextIdentifiesMissingChecklistRow() {
		ResidentialLoanApplication loan = application(GENERATION);
		catalogDocument();
		Test.startTest();
		Map<String, Object> context = FSC_DocumentacionContratosService.getContexto(loan.Id);
		Test.stopTest();
		Assert.areEqual(false, context.get('documentosAprobados'), 'Un documento del catálogo sin fila permanece pendiente.');
	}

	@IsTest
	static void requestReopensReviewedDocuments() {
		ResidentialLoanApplication loan = application(GENERATION);
		FSC_SolicitudDeCreditoYChecklistDeDocs__c row = documentRow(loan.Id, true, 'Aprobado');
		Test.startTest();
		FSC_DocumentacionContratosService.solicitarDocumentacion(loan.Id, 'Adjuntar soporte actualizado');
		Test.stopTest();
		ResidentialLoanApplication requested = [
			SELECT FSC_Subestado__c, FSC_DocumentacionExtraContratos__c, FSC_FechaPedidoDocsContratos__c
			FROM ResidentialLoanApplication
			WHERE Id = :loan.Id
		];
		Assert.areEqual(DOCUMENTATION, requested.FSC_Subestado__c, 'Debe devolver al creador para completar documentos.');
		Assert.isTrue(requested.FSC_DocumentacionExtraContratos__c.contains('Adjuntar soporte actualizado'), 'Debe registrar el pedido.');
		Assert.isNotNull(requested.FSC_FechaPedidoDocsContratos__c, 'Debe fechar el pedido.');
		Assert.areEqual(
			'Pendiente',
			[SELECT FSC_EstadoRevision__c FROM FSC_SolicitudDeCreditoYChecklistDeDocs__c WHERE Id = :row.Id].FSC_EstadoRevision__c,
			'Debe reabrir la revisión de los documentos.'
		);
	}

	@IsTest
	static void requestPreservesPreviousHistory() {
		ResidentialLoanApplication loan = application(GENERATION);
		update new ResidentialLoanApplication(Id = loan.Id, FSC_DocumentacionExtraContratos__c = 'Pedido anterior');
		Test.startTest();
		FSC_DocumentacionContratosService.solicitarDocumentacion(loan.Id, 'Nuevo soporte');
		Test.stopTest();
		String history = [SELECT FSC_DocumentacionExtraContratos__c FROM ResidentialLoanApplication WHERE Id = :loan.Id]
		.FSC_DocumentacionExtraContratos__c;
		Assert.isTrue(history.startsWith('Pedido anterior\n\n'), 'Debe conservar el historial anterior.');
		Assert.isTrue(history.contains('Nuevo soporte'), 'Debe agregar el nuevo pedido.');
	}

	@IsTest
	static void sendsDocumentsAfterNewRequestedFileIsUploaded() {
		ResidentialLoanApplication loan = application(DOCUMENTATION);
		documentRow(loan.Id, true, 'Aprobado');
		update new ResidentialLoanApplication(Id = loan.Id, FSC_FechaPedidoDocsContratos__c = System.now().addMinutes(-5));
		upload(loan.Id);
		Test.startTest();
		FSC_DocumentacionContratosService.enviarARevision(loan.Id);
		Test.stopTest();
		Assert.areEqual(
			GENERATION,
			[SELECT FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :loan.Id].FSC_Subestado__c,
			'Debe volver a generación al atender el pedido.'
		);
	}

	@IsTest
	static void rejectsSendingDocumentWithoutAttachment() {
		ResidentialLoanApplication loan = application(DOCUMENTATION);
		documentRow(loan.Id, false, 'Pendiente');
		Test.startTest();
		try {
			FSC_DocumentacionContratosService.enviarARevision(loan.Id);
			Assert.fail('No debe enviar documentos sin archivo ni marca No aplica.');
		} catch (AuraHandledException expected) {
			Assert.areEqual(
				DOCUMENTATION,
				[SELECT FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :loan.Id].FSC_Subestado__c,
				'Debe conservar la etapa si falta un archivo.'
			);
		}
		Test.stopTest();
	}

	@IsTest
	static void rejectsSendingWithoutNewRequestedFile() {
		ResidentialLoanApplication loan = application(DOCUMENTATION);
		documentRow(loan.Id, true, 'Aprobado');
		update new ResidentialLoanApplication(Id = loan.Id, FSC_FechaPedidoDocsContratos__c = System.now().addMinutes(-5));
		Test.startTest();
		try {
			FSC_DocumentacionContratosService.enviarARevision(loan.Id);
			Assert.fail('El pedido requiere un archivo nuevo, aunque el checklist esté aprobado.');
		} catch (AuraHandledException expected) {
			Assert.areEqual(
				DOCUMENTATION,
				[SELECT FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :loan.Id].FSC_Subestado__c,
				'Debe conservar la etapa hasta recibir el archivo.'
			);
		}
		Test.stopTest();
	}

	@IsTest
	static void rejectsGenerationWithPendingReview() {
		ResidentialLoanApplication loan = application(GENERATION);
		documentRow(loan.Id, true, 'Pendiente');
		Test.startTest();
		try {
			FSC_DocumentacionContratosService.validarGeneracion(loan.Id);
			Assert.fail('No debe permitir generar con documentos pendientes.');
		} catch (AuraHandledException expected) {
			Assert.areEqual(
				false,
				FSC_DocumentacionContratosService.getContexto(loan.Id).get('documentosAprobados'),
				'Debe informar la revisión pendiente.'
			);
		}
		Test.stopTest();
	}

	@IsTest
	static void rejectsUnassignedReviewer() {
		ResidentialLoanApplication loan = application(GENERATION);
		FSC_RoleAuthorizationService.testPagaresPermission = false;
		Test.startTest();
		try {
			FSC_DocumentacionContratosService.validarAccesoResponsable(loan.Id);
			Assert.fail('Debe rechazar a un usuario sin el permiso de revisión.');
		} catch (AuraHandledException expected) {
			Assert.areEqual(false, FSC_DocumentacionContratosService.getContexto(loan.Id).get('puedeRevisar'), 'Debe reflejar la falta de acceso.');
		}
		Test.stopTest();
	}

	@IsTest
	static void rejectsRequestsOutsideGenerationStage() {
		ResidentialLoanApplication loan = application(DOCUMENTATION);
		Test.startTest();
		try {
			FSC_DocumentacionContratosService.solicitarDocumentacion(loan.Id, 'Soporte');
			Assert.fail('No debe pedir documentación desde una etapa ajena a generación.');
		} catch (AuraHandledException expected) {
			Assert.isNull(
				[SELECT FSC_DocumentacionExtraContratos__c FROM ResidentialLoanApplication WHERE Id = :loan.Id].FSC_DocumentacionExtraContratos__c,
				'No debe registrar un pedido fuera de etapa.'
			);
		}
		Test.stopTest();
	}

	@IsTest
	static void rejectsBlankRequest() {
		ResidentialLoanApplication loan = application(GENERATION);
		Test.startTest();
		try {
			FSC_DocumentacionContratosService.solicitarDocumentacion(loan.Id, ' ');
			Assert.fail('Debe exigir un pedido no vacío.');
		} catch (AuraHandledException expected) {
			Assert.isNull(
				[SELECT FSC_FechaPedidoDocsContratos__c FROM ResidentialLoanApplication WHERE Id = :loan.Id].FSC_FechaPedidoDocsContratos__c,
				'No debe fechar un pedido inválido.'
			);
		}
		Test.stopTest();
	}

	@IsTest
	static void rejectsOversizedRequest() {
		ResidentialLoanApplication loan = application(GENERATION);
		Test.startTest();
		try {
			FSC_DocumentacionContratosService.solicitarDocumentacion(loan.Id, 'X'.repeat(501));
			Assert.fail('Debe respetar el límite de 500 caracteres por pedido.');
		} catch (AuraHandledException expected) {
			Assert.isNull(
				[SELECT FSC_FechaPedidoDocsContratos__c FROM ResidentialLoanApplication WHERE Id = :loan.Id].FSC_FechaPedidoDocsContratos__c,
				'No debe modificar un pedido rechazado.'
			);
		}
		Test.stopTest();
	}

	@IsTest
	static void rejectsHistoryOverflow() {
		ResidentialLoanApplication loan = application(GENERATION);
		String history = 'X'.repeat(1990);
		update new ResidentialLoanApplication(Id = loan.Id, FSC_DocumentacionExtraContratos__c = history);
		Test.startTest();
		try {
			FSC_DocumentacionContratosService.solicitarDocumentacion(loan.Id, 'Nuevo soporte');
			Assert.fail('No debe truncar el historial al superar 2000 caracteres.');
		} catch (AuraHandledException expected) {
			Assert.areEqual(
				history,
				[SELECT FSC_DocumentacionExtraContratos__c FROM ResidentialLoanApplication WHERE Id = :loan.Id].FSC_DocumentacionExtraContratos__c,
				'Debe conservar intacto el historial anterior.'
			);
		}
		Test.stopTest();
	}

	@IsTest
	static void rejectsMissingApplicationId() {
		Test.startTest();
		try {
			FSC_DocumentacionContratosService.getContexto(null);
			Assert.fail('Debe exigir una solicitud.');
		} catch (AuraHandledException expected) {
			Assert.isNotNull(expected, 'Debe rechazar el identificador nulo.');
		}
		Test.stopTest();
	}

	@IsTest
	static void routesPymeWithContractChecklistToIndicacionLegalThenDocumentation() {
		ResidentialLoanApplication loan = application(GENERATION);
		catalogDocument();
		Test.startTest();
		FSC_DocumentacionContratosService.encaminarEntradas(new List<ResidentialLoanApplication>{ loan }, null);
		Assert.areEqual(
			FSC_BancaSeguroLegalParaleloService.SUBESTADO_INDICACION_LEGAL,
			loan.FSC_Subestado__c,
			'Primero debe ingresar a Indicación documental Legal.'
		);
		loan.FSC_IndicacionLegalCompletada__c = true;
		loan.FSC_Subestado__c = GENERATION;
		FSC_DocumentacionContratosService.encaminarEntradas(new List<ResidentialLoanApplication>{ loan }, null);
		Test.stopTest();
		Assert.areEqual(DOCUMENTATION, loan.FSC_Subestado__c, 'Una vez completada la indicación legal pasa a Documentación para contratos.');
	}
}