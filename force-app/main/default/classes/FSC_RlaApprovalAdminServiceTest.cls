@IsTest
private class FSC_RlaApprovalAdminServiceTest {
	private static final String SUBESTADO_ANALISIS = 'An\u00E1lisis de cr\u00E9dito';

	private static ResidentialLoanApplication createRla() {
		Account acc = new Account(Name = 'Cuenta Service ' + System.now().getTime(), ACC_NumIdentificacion__c = '00108803610');
		insert acc;

		ResidentialLoanApplication rla = new ResidentialLoanApplication(
			Name = 'RLA Service ' + System.now().getTime(),
			AccountId = acc.Id,
			RecordTypeId = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
				.get('FSC_Solicitud_Credito_Consumo')
				.getRecordTypeId(),
			Status = 'En proceso',
			FSC_Subestado__c = SUBESTADO_ANALISIS,
			FSC_ActoNumeroPagare__c = 'ACTSERV',
			FSC_Pagares_y_Plantillas_Generados__c = false,
			FSC_Monto__c = 5000,
			FSC_Plazo_meses__c = '24',
			FSC_TasaInteres__c = 14,
			FSC_Aprobado_con_Condiciones__c = false,
			FSC_lineaFinanciera__c = '32',
			FSC_subAplicacion__c = '401'
		);
		insert rla;
		return rla;
	}

	@IsTest
	static void sendToSupervisor_marksFlagWhenNoWorkitems() {
		ResidentialLoanApplication rla = createRla();

		Test.startTest();
		FSC_RlaApprovalAdminService.sendToSupervisor(rla.Id);
		Test.stopTest();

		ResidentialLoanApplication refreshed = [
			SELECT FSC_DebeRevisarSupervisor__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];

		System.assertEquals(true, refreshed.FSC_DebeRevisarSupervisor__c);
	}

	@IsTest
	static void returnToAnalyst_updatesFieldsWhenNoWorkitems() {
		ResidentialLoanApplication rla = createRla();
		String reason = 'x'.repeat(2000);
		update new ResidentialLoanApplication(Id = rla.Id, FSC_DebeRevisarSupervisor__c = true);

		Test.startTest();
		FSC_RlaApprovalAdminService.returnToAnalyst(rla.Id, reason);
		Test.stopTest();

		ResidentialLoanApplication refreshed = [
			SELECT FSC_DebeRevisarSupervisor__c, FSC_ObservacionSupervisor__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];

		System.assertEquals(false, refreshed.FSC_DebeRevisarSupervisor__c);
		Assert.areEqual(reason, refreshed.FSC_ObservacionSupervisor__c, 'Debe conservar los 2000 caracteres del motivo.');
	}

	@IsTest
	static void returnToBusiness_updatesFieldsWhenNoWorkitems() {
		ResidentialLoanApplication rla = createRla();
		update new ResidentialLoanApplication(
			Id = rla.Id,
			FSC_DebeRevisarSupervisor__c = true,
			FSC_DebeRevisarComite__c = true,
			FSC_Doc_Completa_Analisis__c = true
		);

		Test.startTest();
		FSC_RlaApprovalAdminService.returnToBusiness(rla.Id, 'devolver a oficial', 'FSC_CP_Supervisor');
		Test.stopTest();

		ResidentialLoanApplication refreshed = [
			SELECT
				FSC_DebeRevisarSupervisor__c,
				FSC_DebeRevisarComite__c,
				FSC_Doc_Completa_Analisis__c,
				FSC_Subestado__c,
				FSC_SubetapaAnalisis__c,
				FSC_ObservacionSupervisor__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];

		System.assertEquals(false, refreshed.FSC_DebeRevisarSupervisor__c);
		System.assertEquals(false, refreshed.FSC_DebeRevisarComite__c);
		System.assertEquals(false, refreshed.FSC_Doc_Completa_Analisis__c);
		System.assertEquals('Recepción de documentos – Análisis', refreshed.FSC_Subestado__c);
		System.assertEquals('Validación de Documentos', refreshed.FSC_SubetapaAnalisis__c);
		System.assertEquals('devolver a oficial', refreshed.FSC_ObservacionSupervisor__c);
	}

	@IsTest
	static void returnToBusiness_preservesAnalystReasonAtLimit() {
		ResidentialLoanApplication application = createRla();
		String reason = 'x'.repeat(2000);

		Test.startTest();
		FSC_RlaApprovalAdminService.returnToBusiness(application.Id, reason, 'FSC_CP_Analista_Credito');
		Test.stopTest();

		ResidentialLoanApplication saved = [
			SELECT FSC_ObservacionAnalistaDeCredito__c
			FROM ResidentialLoanApplication
			WHERE Id = :application.Id
		];
		Assert.areEqual(reason, saved.FSC_ObservacionAnalistaDeCredito__c, 'Debe conservar los 2000 caracteres escritos por el analista.');
	}

	@IsTest
	static void devolverANegocio_registraObservacionDelAdministrador() {
		ResidentialLoanApplication rla = createRla();

		Test.startTest();
		FSC_RlaApprovalAdminService.returnToBusiness(rla.Id, 'devolver como administrador', 'FSC_CP_Administrador');
		Test.stopTest();

		ResidentialLoanApplication refreshed = [
			SELECT FSC_ObservacionAdministrador__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		System.assertEquals('devolver como administrador', refreshed.FSC_ObservacionAdministrador__c);
	}

	@IsTest
	static void devolverANegocio_rechazaPermisoDesconocido() {
		ResidentialLoanApplication rla = createRla();
		Boolean thrown = false;

		Test.startTest();
		try {
			FSC_RlaApprovalAdminService.returnToBusiness(rla.Id, 'motivo', 'FSC_CP_Desconocido');
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		Test.stopTest();

		System.assertEquals(true, thrown, 'Debe rechazar un permiso personalizado no admitido.');
	}

	@IsTest
	static void isRecallPermissionIssue_detectsPermissionMessages() {
		System.assertEquals(
			true,
			FSC_RlaApprovalAdminService.isRecallPermissionIssue('INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY: cannot recall approval request')
		);
		System.assertEquals(false, FSC_RlaApprovalAdminService.isRecallPermissionIssue('No se encontro workitem activo'));
	}

	@IsTest
	static void sendToSupervisor_throwsWhenIdIsNull() {
		Boolean thrown = false;

		Test.startTest();
		try {
			FSC_RlaApprovalAdminService.sendToSupervisor(null);
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		Test.stopTest();

		System.assertEquals(true, thrown);
	}

	@IsTest
	static void returnToAnalyst_validatesInputs() {
		Boolean thrown = false;
		String longMotivo = '';
		for (Integer i = 0; i < 2001; i++) {
			longMotivo += 'x';
		}

		try {
			FSC_RlaApprovalAdminService.returnToAnalyst(null, 'x');
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		System.assertEquals(true, thrown);

		thrown = false;
		try {
			FSC_RlaApprovalAdminService.returnToAnalyst(UserInfo.getUserId(), '');
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		System.assertEquals(true, thrown);

		thrown = false;
		Test.startTest();
		try {
			FSC_RlaApprovalAdminService.returnToAnalyst(UserInfo.getUserId(), longMotivo);
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		Test.stopTest();
		System.assertEquals(true, thrown);
	}

	@IsTest
	static void returnToBusiness_validatesInputs() {
		Boolean thrown = false;
		String longMotivo = '';
		for (Integer i = 0; i < 2001; i++) {
			longMotivo += 'x';
		}

		try {
			FSC_RlaApprovalAdminService.returnToBusiness(null, 'x', 'FSC_CP_Supervisor');
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		System.assertEquals(true, thrown);

		thrown = false;
		try {
			FSC_RlaApprovalAdminService.returnToBusiness(UserInfo.getUserId(), '', 'FSC_CP_Supervisor');
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		System.assertEquals(true, thrown);

		thrown = false;
		Test.startTest();
		try {
			FSC_RlaApprovalAdminService.returnToBusiness(UserInfo.getUserId(), longMotivo, 'FSC_CP_Supervisor');
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		Test.stopTest();
		System.assertEquals(true, thrown);
	}

	@IsTest
	static void clienteAceptaCondicion_consumoSimpleAvanzaAFirmas() {
		ResidentialLoanApplication rla = createRla();

		Test.startTest();
		FSC_RlaApprovalAdminService.ejecutarDecisionCliente(rla.Id, FSC_RlaApprovalAdminService.ACCION_CLIENTE_ACEPTA, 'auditoria');
		Test.stopTest();

		ResidentialLoanApplication refreshed = [
			SELECT FSC_Subestado__c, FSC_SolicitudAprobadaPorComite__c, FSC_FechaYHoraAprobacionComite__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		Assert.areEqual(
			'Gestionar firmas',
			refreshed.FSC_Subestado__c,
			'El consumo simple debe generar el pagaré y avanzar automáticamente a firmas.'
		);
		Assert.isTrue(refreshed.FSC_SolicitudAprobadaPorComite__c, 'Debe conservar la aprobación del comité después de aceptar.');
		Assert.isNotNull(refreshed.FSC_FechaYHoraAprobacionComite__c, 'Debe registrar la fecha de aprobación.');
	}

	@IsTest
	static void clienteRechazaCondicion_cierraSolicitudYRegistraAuditoriaEnRecall() {
		ResidentialLoanApplication rla = createRla();
		Approval.ProcessSubmitRequest request = new Approval.ProcessSubmitRequest();
		request.setObjectId(rla.Id);
		request.setProcessDefinitionNameOrId('FSC_AnalistasDeCredito');
		request.setSkipEntryCriteria(true);
		request.setNextApproverIds(new List<Id>{ UserInfo.getUserId() });
		System.assertEquals(true, Approval.process(request).isSuccess());
		String auditoria = 'Cliente no acepta. Ejecutado por: Oficial Test (' + UserInfo.getUserId() + ').';

		Test.startTest();
		FSC_RlaApprovalAdminService.ejecutarDecisionCliente(rla.Id, FSC_RlaApprovalAdminService.ACCION_CLIENTE_RECHAZA, auditoria);
		Test.stopTest();

		ResidentialLoanApplication refreshed = [SELECT Status, FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :rla.Id];
		System.assertEquals('Cerrada Perdida', refreshed.Status);
		System.assertEquals('Rechazada por cliente', refreshed.FSC_Subestado__c);
		System.assertEquals(0, [SELECT COUNT() FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId = :rla.Id]);

		List<ProcessInstanceHistory> pasosRemovidos = new List<ProcessInstanceHistory>();
		for (ProcessInstance instancia : [
			SELECT (SELECT StepStatus, Comments FROM StepsAndWorkitems WHERE StepStatus = 'Removed')
			FROM ProcessInstance
			WHERE TargetObjectId = :rla.Id
		]) {
			pasosRemovidos.addAll(instancia.StepsAndWorkitems);
		}
		System.assertEquals(1, pasosRemovidos.size());
		System.assert(pasosRemovidos[0].Comments.contains(UserInfo.getUserId()), 'El recall debe registrar quién ejecutó la acción.');
	}

	@IsTest
	static void ejecutarDecisionCliente_validaEntradas() {
		Boolean thrown = false;
		try {
			FSC_RlaApprovalAdminService.ejecutarDecisionCliente(UserInfo.getUserId(), 'OTRA', null);
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		System.assertEquals(true, thrown, 'Debe rechazar una acción desconocida.');

		thrown = false;
		try {
			FSC_RlaApprovalAdminService.clienteAceptaCondicion(null, null);
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		System.assertEquals(true, thrown);

		thrown = false;
		try {
			FSC_RlaApprovalAdminService.clienteRechazaCondicion(null, null);
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		System.assertEquals(true, thrown);
	}

	@IsTest
	static void buildRecallComment_agregaAuditoria() {
		System.assertEquals('Proceso cancelado desde sistema.', FSC_RlaApprovalAdminService.buildRecallComment(null));
		System.assertEquals(
			'Proceso cancelado desde sistema. Ejecutado por: X',
			FSC_RlaApprovalAdminService.buildRecallComment(' Ejecutado por: X ')
		);
		System.assertEquals(4000, FSC_RlaApprovalAdminService.buildRecallComment('x'.repeat(5000)).length());
	}

	@IsTest
	static void buildRecallFailure_returnsDefaultException() {
		AuraHandledException ex = FSC_RlaApprovalAdminService.buildRecallFailure(null);
		System.assertNotEquals(null, ex);
	}

	@IsTest
	static void removeWorkItem_throwsDefaultErrorWhenForced() {
		Boolean thrown = false;
		FSC_RlaApprovalAdminService.testForceRemoveFailure = true;

		Test.startTest();
		try {
			FSC_RlaApprovalAdminService.removeWorkItem(UserInfo.getUserId());
		} catch (AuraHandledException ex) {
			thrown = true;
			System.assertNotEquals(null, ex);
		}
		Test.stopTest();

		FSC_RlaApprovalAdminService.testForceRemoveFailure = false;
		System.assertEquals(true, thrown);
	}

	// ---------------------------------------------------------------- SOL-0386: Retomar solicitud
	private static ResidentialLoanApplication createCerradaPerdida(String subestadoCierre) {
		ResidentialLoanApplication rla = createRla();
		update new ResidentialLoanApplication(
			Id = rla.Id,
			FSC_Resultado_Buro__c = 'Referido',
			FSC_Aprobado_con_Condiciones__c = true,
			FSC_SolicitudAprobadaPorComite__c = true,
			FSC_DocumentacionValidadaAnalista__c = true
		);
		update new ResidentialLoanApplication(Id = rla.Id, Status = 'Cerrada Perdida', FSC_Subestado__c = subestadoCierre);
		return rla;
	}

	private static String capturarError(Id rlaId, String motivo) {
		try {
			FSC_RlaApprovalAdminService.retomarSolicitud(rlaId, motivo);
		} catch (AuraHandledException e) {
			return e.getMessage();
		}
		return null;
	}

	@IsTest
	static void retomarSolicitud_exitoDevuelveARecepcionYReiniciaAprobaciones() {
		ResidentialLoanApplication rla = createCerradaPerdida('Rechazada por cliente');
		ResidentialLoanApplication cerrada = [SELECT FSC_FechaCierrePerdida__c FROM ResidentialLoanApplication WHERE Id = :rla.Id];
		Assert.isNotNull(cerrada.FSC_FechaCierrePerdida__c, 'Debe estampar la fecha de cierre perdida.');

		Test.startTest();
		FSC_RlaApprovalAdminService.retomarSolicitud(rla.Id, 'Cliente acepta nuevas condiciones');
		Test.stopTest();

		ResidentialLoanApplication refreshed = [
			SELECT
				Status,
				FSC_Subestado__c,
				FSC_SolicitudRetomada__c,
				FSC_FechaRetomaSolicitud__c,
				FSC_MotivoRetomaSolicitud__c,
				FSC_FechaCierrePerdida__c,
				FSC_Doc_Completa_Analisis__c,
				FSC_DocumentacionValidadaAnalista__c,
				FSC_Aprobado_con_Condiciones__c,
				FSC_SolicitudAprobadaPorComite__c,
				FSC_CreditoAprobado__c,
				FSC_InstanciaAprobacion__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		Assert.areEqual('En proceso', refreshed.Status);
		Assert.areEqual('Recepci\u00F3n de documentos \u2013 An\u00E1lisis', refreshed.FSC_Subestado__c);
		Assert.isTrue(refreshed.FSC_SolicitudRetomada__c, 'Debe quedar marcada como retomada.');
		Assert.isNotNull(refreshed.FSC_FechaRetomaSolicitud__c);
		Assert.isTrue(refreshed.FSC_MotivoRetomaSolicitud__c.contains('Cliente acepta nuevas condiciones'));
		Assert.isNull(refreshed.FSC_FechaCierrePerdida__c, 'Debe limpiar la fecha de cierre perdida.');
		Assert.isFalse(refreshed.FSC_Doc_Completa_Analisis__c);
		Assert.isFalse(refreshed.FSC_DocumentacionValidadaAnalista__c);
		Assert.isFalse(refreshed.FSC_Aprobado_con_Condiciones__c);
		Assert.isFalse(refreshed.FSC_SolicitudAprobadaPorComite__c);
		Assert.isFalse(refreshed.FSC_CreditoAprobado__c);
		Assert.isNull(refreshed.FSC_InstanciaAprobacion__c);
	}

	@IsTest
	static void retomarSolicitud_segundaVezBloqueada() {
		ResidentialLoanApplication rla = createCerradaPerdida('Rechazado por an\u00E1lisis');
		FSC_RlaApprovalAdminService.retomarSolicitud(rla.Id, 'Primera retoma');
		update new ResidentialLoanApplication(Id = rla.Id, Status = 'Cerrada Perdida', FSC_Subestado__c = 'Rechazado por an\u00E1lisis');

		String error = capturarError(rla.Id, 'Segunda retoma');

		Assert.isNotNull(error, 'Debe bloquear la segunda reapertura.');
		Assert.isTrue(error.contains('segunda reapertura'), error);
	}

	@IsTest
	static void retomarSolicitud_vencidaTras45DiasBloqueada() {
		ResidentialLoanApplication rla = createCerradaPerdida('Rechazado por an\u00E1lisis');
		update new ResidentialLoanApplication(Id = rla.Id, FSC_FechaCierrePerdida__c = System.now().addDays(-46));

		String error = capturarError(rla.Id, 'Fuera de plazo');

		Assert.isNotNull(error);
		Assert.isTrue(error.contains('45'), error);
	}

	@IsTest
	static void retomarSolicitud_dia45AunPermitida() {
		ResidentialLoanApplication rla = createCerradaPerdida('Rechazado por an\u00E1lisis');
		update new ResidentialLoanApplication(Id = rla.Id, FSC_FechaCierrePerdida__c = System.now().addDays(-44));

		Assert.isNull(capturarError(rla.Id, 'Dentro del plazo'), 'Debe permitir retomar dentro de los 45 d\u00EDas.');
	}

	@IsTest
	static void retomarSolicitud_rechazadaPorPlaBloqueada() {
		ResidentialLoanApplication rla = createCerradaPerdida('Rechazado por PLA');

		String error = capturarError(rla.Id, 'PLA');

		Assert.isNotNull(error);
		Assert.isTrue(error.contains('PLA'), error);
	}

	@IsTest
	static void retomarSolicitud_buroNoReferidoBloqueada() {
		ResidentialLoanApplication rla = createCerradaPerdida('Rechazado por Bur\u00F3');
		update new ResidentialLoanApplication(Id = rla.Id, FSC_Resultado_Buro__c = 'Rechazado');

		String error = capturarError(rla.Id, 'Buro');

		Assert.isNotNull(error);
		Assert.isTrue(error.contains('Bur'), error);
	}

	@IsTest
	static void retomarSolicitud_validacionesBasicas() {
		ResidentialLoanApplication enProceso = createRla();
		Assert.isNotNull(capturarError(null, 'x'), 'Debe exigir la solicitud.');
		Assert.isNotNull(capturarError(enProceso.Id, ' '), 'Debe exigir el motivo.');
		Assert.isNotNull(capturarError(enProceso.Id, 'x'.repeat(901)), 'Debe limitar el motivo.');
		String noCerrada = capturarError(enProceso.Id, 'motivo');
		Assert.isTrue(noCerrada.contains('Cerrada Perdida'), noCerrada);
	}

	@IsTest
	static void estampaYLimpiaFechaCierrePerdida() {
		ResidentialLoanApplication rla = createRla();
		Assert.isNull([SELECT FSC_FechaCierrePerdida__c FROM ResidentialLoanApplication WHERE Id = :rla.Id].FSC_FechaCierrePerdida__c);

		update new ResidentialLoanApplication(Id = rla.Id, FSC_Resultado_Buro__c = 'Referido');
		update new ResidentialLoanApplication(Id = rla.Id, Status = 'Cerrada Perdida', FSC_Subestado__c = 'Rechazado por an\u00E1lisis');
		Assert.isNotNull([SELECT FSC_FechaCierrePerdida__c FROM ResidentialLoanApplication WHERE Id = :rla.Id].FSC_FechaCierrePerdida__c);

		update new ResidentialLoanApplication(Id = rla.Id, Status = 'En proceso', FSC_Subestado__c = 'Recepci\u00F3n de documentos \u2013 An\u00E1lisis');
		Assert.isNull([SELECT FSC_FechaCierrePerdida__c FROM ResidentialLoanApplication WHERE Id = :rla.Id].FSC_FechaCierrePerdida__c);
	}

}