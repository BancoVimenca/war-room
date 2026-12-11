@IsTest
private class FSC_DevolucionesCreditoAuditTest {
	private static final String SUBESTADO_ANALISIS = 'Análisis de crédito';
	private static final String SUBESTADO_RECEPCION = 'Recepción de documentos – Análisis';

	@TestSetup
	static void setupData() {
		System.runAs(new User(Id = UserInfo.getUserId())) {
			PermissionSet permiso = [SELECT Id FROM PermissionSet WHERE Name = 'FSC_PS_Administrador' LIMIT 1];
			if (
				[SELECT COUNT() FROM PermissionSetAssignment WHERE AssigneeId = :UserInfo.getUserId() AND PermissionSetId = :permiso.Id] == 0
			) {
				insert new PermissionSetAssignment(AssigneeId = UserInfo.getUserId(), PermissionSetId = permiso.Id);
			}
		}
	}

	private static ResidentialLoanApplication createRla(String subestado) {
		Account acc = new Account(Name = 'Cuenta Audit ' + System.now().getTime(), ACC_NumIdentificacion__c = '00108803619');
		insert acc;

		ResidentialLoanApplication rla = new ResidentialLoanApplication(
			Name = 'RLA Audit ' + System.now().getTime(),
			AccountId = acc.Id,
			RecordTypeId = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
				.get('FSC_Solicitud_Credito_Consumo')
				.getRecordTypeId(),
			Status = 'En proceso',
			FSC_Subestado__c = subestado,
			FSC_Resultado_Buro__c = 'Referido',
			FSC_Doc_Completa_Analisis__c = true,
			FSC_Monto__c = 15000,
			FSC_Plazo_meses__c = '24',
			FSC_TasaInteres__c = 14,
			FSC_Aprobado_con_Condiciones__c = false,
			FSC_lineaFinanciera__c = '32',
			FSC_subAplicacion__c = '401'
		);
		insert rla;
		return rla;
	}

	private static List<FSC_SolicitudDeCreditoYChecklistDeDocs__c> createChecklistItems(Id rlaId) {
		List<FSC_ChecklistDocumentos__c> docs = new List<FSC_ChecklistDocumentos__c>{
			new FSC_ChecklistDocumentos__c(
				FSC_TipoDeSolicitudDeCredito__c = 'Solicitud de crédito consumo a sola firma',
				FSC_CategoriaDelDocumento__c = 'Documentos para análisis',
				FSC_NroDeDocumento__c = 1,
				FSC_NombreDelDocumento__c = 'Cédula del solicitante'
			),
			new FSC_ChecklistDocumentos__c(
				FSC_TipoDeSolicitudDeCredito__c = 'Solicitud de crédito consumo a sola firma',
				FSC_CategoriaDelDocumento__c = 'Documentos para análisis',
				FSC_NroDeDocumento__c = 2,
				FSC_NombreDelDocumento__c = 'Carta laboral actualizada'
			)
		};
		insert docs;

		List<FSC_SolicitudDeCreditoYChecklistDeDocs__c> joins = new List<FSC_SolicitudDeCreditoYChecklistDeDocs__c>{
			new FSC_SolicitudDeCreditoYChecklistDeDocs__c(
				FSC_SolicitudDeCredito__c = rlaId,
				FSC_Documento__c = docs[0].Id,
				FSC_NoAplica__c = true,
				FSC_EstadoRevision__c = 'Aprobado'
			),
			new FSC_SolicitudDeCreditoYChecklistDeDocs__c(
				FSC_SolicitudDeCredito__c = rlaId,
				FSC_Documento__c = docs[1].Id,
				FSC_NoAplica__c = false,
				FSC_EstadoRevision__c = 'Pendiente',
				FSC_Comentario__c = 'Adjuntar carta firmada con sello de RRHH'
			)
		};
		insert joins;
		return joins;
	}

	@IsTest
	static void shouldTrackMultipleReturnsAndOfficialResendWithoutOverwritingHistory() {
		ResidentialLoanApplication rla = createRla(SUBESTADO_ANALISIS);
		List<FSC_SolicitudDeCreditoYChecklistDeDocs__c> joins = createChecklistItems(rla.Id);

		Test.startTest();
		// Devolución #1 (captura docs[1] en Pendiente)
		FSC_RlaApprovalAdminService.returnToBusiness(
			rla.Id,
			'Primera devolución: falta sello en carta laboral.',
			'FSC_CP_Analista_Credito',
			UserInfo.getUserId()
		);

		// Oficial subsana marcando No aplica y reenvía a revisión
		update new FSC_SolicitudDeCreditoYChecklistDeDocs__c(Id = joins[1].Id, FSC_NoAplica__c = true);
		FSC_RlaAccionesController.marcarDocCompletaAnalisis(rla.Id);

		// Devolución #2
		update new ResidentialLoanApplication(Id = rla.Id, FSC_Subestado__c = SUBESTADO_ANALISIS);
		FSC_RlaApprovalAdminService.returnToBusiness(
			rla.Id,
			'Segunda devolución: actualizar estados bancarios del último trimestre.',
			'FSC_CP_Supervisor',
			UserInfo.getUserId()
		);

		FSC_DevolucionesCreditoAuditController.AuditSummaryDTO summary = FSC_DevolucionesCreditoAuditController.getAuditHistory(rla.Id);
		Test.stopTest();

		ResidentialLoanApplication updatedRla = [
			SELECT FSC_CantidadDevolucionesAnalisis__c, FSC_FechaUltimaDevolucionAnalisis__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];

		Assert.areEqual(2, Integer.valueOf(updatedRla.FSC_CantidadDevolucionesAnalisis__c), 'Debe contabilizar 2 devoluciones a Oficial.');
		Assert.isNotNull(updatedRla.FSC_FechaUltimaDevolucionAnalisis__c, 'Debe estampar la fecha/hora de la última devolución.');
		Assert.areEqual(2, summary.totalDevoluciones, 'El DTO debe exponer el total de 2 devoluciones.');
		Assert.areEqual(3, summary.items.size(), 'Debe contener las 2 devoluciones y el 1 reenvío intermedio.');

		Boolean foundFirst = false;
		Boolean foundSecond = false;
		Boolean foundResend = false;
		for (FSC_DevolucionesCreditoAuditController.AuditItemDTO item : summary.items) {
			Assert.isFalse(String.isBlank(item.fechaHoraFormatted), 'Cada ítem debe tener fecha y hora formateada.');
			if (item.comentarios.contains('Primera devolución')) {
				foundFirst = true;
				Assert.isTrue(item.documentosPendientes.contains('Carta laboral actualizada'), 'Debe capturar la instantánea documental.');
			} else if (item.comentarios.contains('Segunda devolución')) {
				foundSecond = true;
				Assert.areEqual('Supervisor de crédito', item.rolOrigen);
			} else if (!item.esDevolucion) {
				foundResend = true;
			}
		}
		Assert.isTrue(foundFirst, 'No debe perderse el comentario de la primera devolución.');
		Assert.isTrue(foundSecond, 'Debe registrarse el comentario de la segunda devolución.');
		Assert.isTrue(foundResend, 'Debe registrarse el reenvío intermedio del Oficial.');
	}

	@IsTest
	static void shouldReturnChecklistPreviewForModalReminder() {
		ResidentialLoanApplication rla = createRla(SUBESTADO_ANALISIS);
		List<FSC_SolicitudDeCreditoYChecklistDeDocs__c> joins = createChecklistItems(rla.Id);

		Test.startTest();
		FSC_DevolucionesCreditoAuditController.ReturnChecklistPreviewDTO previewMixed =
			FSC_DevolucionesCreditoAuditController.getReturnChecklistPreview(rla.Id);

		update new FSC_SolicitudDeCreditoYChecklistDeDocs__c(Id = joins[1].Id, FSC_EstadoRevision__c = 'Aprobado');
		FSC_DevolucionesCreditoAuditController.ReturnChecklistPreviewDTO previewAllApproved =
			FSC_DevolucionesCreditoAuditController.getReturnChecklistPreview(rla.Id);
		Test.stopTest();

		Assert.areEqual(2, previewMixed.totalDocumentosAnalisis);
		Assert.areEqual(1, previewMixed.documentosAprobados);
		Assert.areEqual(1, previewMixed.documentosPendientesUObservados);
		Assert.isFalse(previewMixed.todosAprobados);
		Assert.areEqual(1, previewMixed.documentosAprobadosDetalle.size(), 'Debe detallar el documento aprobado disponible para reabrir.');
		Assert.areEqual(joins[0].Id, previewMixed.documentosAprobadosDetalle[0].joinId);

		Assert.areEqual(2, previewAllApproved.documentosAprobados);
		Assert.areEqual(0, previewAllApproved.documentosPendientesUObservados);
		Assert.isTrue(previewAllApproved.todosAprobados, 'Debe alertar que todos siguen aprobados.');
		Assert.areEqual(2, previewAllApproved.documentosAprobadosDetalle.size(), 'Debe detallar ambos documentos aprobados.');
	}

	@IsTest
	static void shouldSupportRestEndpointWithOriginatingUserAndValidateNullInputs() {
		ResidentialLoanApplication rla = createRla(SUBESTADO_ANALISIS);

		RestContext.request = new RestRequest();
		RestContext.request.requestUri = '/services/apexrest/fsc/rla-approval-admin/return-to-business';
		RestContext.request.httpMethod = 'POST';
		RestContext.request.requestBody = Blob.valueOf(
			JSON.serialize(
				new Map<String, Object>{
					'residentialLoanApplicationId' => rla.Id,
					'motivo' => 'Devolución vía REST Admin preservando analista.',
					'permisoOrigen' => 'FSC_CP_Analista_Credito',
					'ejecutorUserId' => UserInfo.getUserId()
				}
			)
		);
		RestContext.response = new RestResponse();

		Test.startTest();
		FSC_RlaApprovalAdminReturnToBusinessRest.returnToBusiness();
		Assert.areEqual(200, RestContext.response.statusCode);

		// Ramas de validación 400 y 500 del endpoint REST
		RestContext.request.requestBody = Blob.valueOf('{}');
		FSC_RlaApprovalAdminReturnToBusinessRest.returnToBusiness();
		Assert.areEqual(400, RestContext.response.statusCode);

		RestContext.request.requestBody = Blob.valueOf(
			JSON.serialize(new Map<String, Object>{ 'residentialLoanApplicationId' => rla.Id, 'motivo' => '' })
		);
		FSC_RlaApprovalAdminReturnToBusinessRest.returnToBusiness();
		Assert.areEqual(400, RestContext.response.statusCode);

		RestContext.request.requestBody = Blob.valueOf(
			JSON.serialize(
				new Map<String, Object>{
					'residentialLoanApplicationId' => rla.Id,
					'motivo' => 'Motivo',
					'permisoOrigen' => 'PERMISO_INVALIDO'
				}
			)
		);
		FSC_RlaApprovalAdminReturnToBusinessRest.returnToBusiness();
		Assert.areEqual(500, RestContext.response.statusCode);
		Test.stopTest();

		FSC_DevolucionesCreditoAuditController.AuditSummaryDTO summary = FSC_DevolucionesCreditoAuditController.getAuditHistory(rla.Id);
		Assert.areEqual(1, summary.totalDevoluciones);
		Assert.areEqual('Devolución vía REST Admin preservando analista.', summary.items[0].comentarios);

		Boolean nullAuditThrown = false;
		try {
			FSC_DevolucionesCreditoAuditController.getAuditHistory(null);
		} catch (AuraHandledException ex) {
			nullAuditThrown = true;
		}
		Assert.isTrue(nullAuditThrown);

		Boolean nullPreviewThrown = false;
		try {
			FSC_DevolucionesCreditoAuditController.getReturnChecklistPreview(null);
		} catch (AuraHandledException ex) {
			nullPreviewThrown = true;
		}
		Assert.isTrue(nullPreviewThrown);
	}
}