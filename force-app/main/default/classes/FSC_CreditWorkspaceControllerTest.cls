@IsTest
private class FSC_CreditWorkspaceControllerTest {

	@TestSetup
	static void makeData() {
		Account acc = new Account(Name = 'Cliente Prueba Workspace');
		insert acc;

		// 1. Solicitud en Análisis
		ResidentialLoanApplication rla1 = new ResidentialLoanApplication(
			Name = 'Crédito Prueba Workspace 1',
			AccountId = acc.Id,
			Status = 'En proceso',
			FSC_Subestado__c = 'Recepción de documentos – Análisis',
			FSC_Monto__c = 500000,
			FSC_UsuarioAnalista__c = UserInfo.getUserId()
		);
		insert rla1;

		// 2. Solicitud en Buró con Excepción
		ResidentialLoanApplication rlaBuro = new ResidentialLoanApplication(
			Name = 'Crédito Prueba Excepcion Buro',
			AccountId = acc.Id,
			Status = 'En proceso',
			FSC_Subestado__c = 'En Motor Buró',
			FSC_SolicitaExcepcionParaRechazoDeBuro__c = true,
			FSC_Monto__c = 350000,
			FSC_UsuarioAnalista__c = UserInfo.getUserId()
		);
		insert rlaBuro;

		// 3. Solicitud en Pagarés
		ResidentialLoanApplication rlaPagares = new ResidentialLoanApplication(
			Name = 'Crédito Prueba Pagares',
			AccountId = acc.Id,
			Status = 'En proceso',
			FSC_Subestado__c = 'Generación de pagarés y plantillas',
			FSC_Monto__c = 200000,
			FSC_UsuarioPagaresYContratos__c = UserInfo.getUserId()
		);
		insert rlaPagares;

		// 4. Solicitud en Firmas
		ResidentialLoanApplication rlaFirmas = new ResidentialLoanApplication(
			Name = 'Crédito Prueba Firmas',
			AccountId = acc.Id,
			Status = 'En proceso',
			FSC_Subestado__c = 'Gestionar firmas',
			FSC_Monto__c = 250000,
			FSC_UsuarioFormalizacion__c = UserInfo.getUserId()
		);
		insert rlaFirmas;

		// 5. Solicitud en Desembolso / Archivo
		ResidentialLoanApplication rlaDesembolso = new ResidentialLoanApplication(
			Name = 'Crédito Prueba Desembolso',
			AccountId = acc.Id,
			Status = 'En proceso',
			FSC_Subestado__c = 'Archivo y custodia',
			FSC_Monto__c = 150000,
			FSC_UsuarioGestionPlanilla__c = UserInfo.getUserId()
		);
		insert rlaDesembolso;

		// 6. Solicitud en Comité y Supervisión
		ResidentialLoanApplication rlaComite = new ResidentialLoanApplication(
			Name = 'Crédito Prueba Comite',
			AccountId = acc.Id,
			Status = 'En proceso',
			FSC_Subestado__c = 'Análisis de crédito',
			FSC_Monto__c = 800000,
			FSC_Resultado_Buro__c = 'Referido',
			FSC_Doc_Completa_Analisis__c = true,
			FSC_Aprobado_con_Condiciones__c = false,
			FSC_SolicitaExcepcionParaRechazoDeBuro__c = true,
			FSC_DebeRevisarComite__c = true,
			FSC_DebeRevisarSupervisor__c = false,
			FSC_UsuarioComite__c = UserInfo.getUserId(),
			FSC_UsuarioSupervisor__c = UserInfo.getUserId()
		);
		insert rlaComite;

		// Solicitud con Excepción hija exclusiva (sin excepción buró) para cubrir rama else-if tieneHija
		ResidentialLoanApplication rlaExcHijaOnly = new ResidentialLoanApplication(
			Name = 'Crédito Prueba Excepcion Hija Exclusiva',
			AccountId = acc.Id,
			Status = 'En proceso',
			FSC_Subestado__c = 'Recepción de documentos – Análisis',
			FSC_Monto__c = 450000
		);
		insert rlaExcHijaOnly;

		// Solicitud cuya excepción fue devuelta con observaciones al Oficial (SOL-0431)
		ResidentialLoanApplication rlaExcObservada = new ResidentialLoanApplication(
			Name = 'Crédito Prueba Excepcion Observada',
			AccountId = acc.Id,
			Status = 'En proceso',
			FSC_Subestado__c = 'Recepción de documentos – Análisis',
			FSC_Monto__c = 410000
		);
		insert rlaExcObservada;

		// Excepción hija pendiente para cubrir mapeos de FSC_Excepcion__c
		List<FSC_ExcepcionesCreditoController.FSC_OpcionExcepcion> opciones =
			FSC_ExcepcionesCreditoController.getOpcionesExcepcion();
		String tipoExc = 'Excepciones de Negocios';
		String detalleExc = 'Excepción de prueba cobertura';
		for (FSC_ExcepcionesCreditoController.FSC_OpcionExcepcion op : opciones) {
			if (op.tipo == 'Excepciones de Negocios') {
				tipoExc = op.tipo;
				detalleExc = op.detalle;
				break;
			}
		}

		insert new List<FSC_Excepcion__c>{
			new FSC_Excepcion__c(
				FSC_Solicitud_Prestamo__c = rlaComite.Id,
				FSC_Estado__c = 'Pendiente',
				FSC_Tipo__c = tipoExc,
				FSC_Detalle__c = detalleExc,
				FSC_Motivo__c = 'Motivo de prueba cobertura'
			),
			new FSC_Excepcion__c(
				FSC_Solicitud_Prestamo__c = rlaExcHijaOnly.Id,
				FSC_Estado__c = 'Pendiente',
				FSC_Tipo__c = tipoExc,
				FSC_Detalle__c = detalleExc,
				FSC_Motivo__c = 'Motivo de prueba hija exclusiva'
			),
			new FSC_Excepcion__c(
				FSC_Solicitud_Prestamo__c = rlaExcObservada.Id,
				FSC_Estado__c = 'Observada',
				FSC_Tipo__c = tipoExc,
				FSC_Detalle__c = detalleExc,
				FSC_Motivo__c = 'Excepción devuelta al oficial con observaciones'
			)
		};

		// 7. Casos de fallback sin usuarios asignados y estados cerrados (Ganada / Perdida)
		insert new List<ResidentialLoanApplication>{
			new ResidentialLoanApplication(
				Name = 'Crédito Sin Analista Asignado',
				AccountId = acc.Id,
				Status = 'En proceso',
				FSC_Subestado__c = 'Análisis de crédito',
				FSC_Monto__c = 120000
			),
			new ResidentialLoanApplication(
				Name = 'Crédito Sin Pagares Asignado',
				AccountId = acc.Id,
				Status = 'En proceso',
				FSC_Subestado__c = 'Generación de pagarés y plantillas',
				FSC_Monto__c = 130000
			),
			new ResidentialLoanApplication(
				Name = 'Crédito Sin Formalizacion Asignado',
				AccountId = acc.Id,
				Status = 'En proceso',
				FSC_Subestado__c = 'Gestionar firmas',
				FSC_Monto__c = 140000
			),
			new ResidentialLoanApplication(
				Name = 'Crédito Sin Planilla Asignado',
				AccountId = acc.Id,
				Status = 'En proceso',
				FSC_Subestado__c = 'Archivo y custodia',
				FSC_Monto__c = 110000
			),
			new ResidentialLoanApplication(
				Name = 'Crédito Fallback Comite',
				AccountId = acc.Id,
				Status = 'En proceso',
				FSC_Subestado__c = 'Documentación para contratos',
				FSC_DebeRevisarComite__c = true,
				FSC_UsuarioComite__c = UserInfo.getUserId(),
				FSC_Monto__c = 90000
			),
			new ResidentialLoanApplication(
				Name = 'Crédito Analisis Comite',
				AccountId = acc.Id,
				Status = 'En proceso',
				FSC_Subestado__c = 'Análisis de crédito',
				FSC_DebeRevisarComite__c = true,
				FSC_UsuarioComite__c = UserInfo.getUserId(),
				FSC_Monto__c = 85000
			),
			new ResidentialLoanApplication(
				Name = 'Crédito Analisis Supervisor',
				AccountId = acc.Id,
				Status = 'En proceso',
				FSC_Subestado__c = 'Análisis de crédito',
				FSC_DebeRevisarSupervisor__c = true,
				FSC_UsuarioSupervisor__c = UserInfo.getUserId(),
				FSC_Monto__c = 88000
			),
			new ResidentialLoanApplication(
				Name = 'Crédito Fallback Supervisor',
				AccountId = acc.Id,
				Status = 'En proceso',
				FSC_Subestado__c = 'Documentación para contratos',
				FSC_DebeRevisarSupervisor__c = true,
				FSC_UsuarioSupervisor__c = UserInfo.getUserId(),
				FSC_Monto__c = 95000
			),
			new ResidentialLoanApplication(
				Name = 'CréditoCerradoGanado',
				AccountId = acc.Id,
				Status = 'Cerrada Ganada',
				FSC_Subestado__c = 'Completado',
				FSC_Monto__c = 300000
			),
			new ResidentialLoanApplication(
				Name = 'CréditoCerradoPerdido',
				AccountId = acc.Id,
				Status = 'Cerrada Perdida',
				FSC_Subestado__c = 'Rechazado por análisis',
				FSC_Monto__c = 180000
			)
		};
	}

	@IsTest
	static void testGetWorkspaceMetricsRoles() {
		Test.startTest();
		FSC_CreditWorkspaceController.WorkspaceMetrics metricsAdmin =
			FSC_CreditWorkspaceController.getWorkspaceMetrics('ADMIN_ALL');

		FSC_CreditWorkspaceController.WorkspaceMetrics metricsAnalista =
			FSC_CreditWorkspaceController.getWorkspaceMetrics('ANALISTA');

		FSC_CreditWorkspaceController.WorkspaceMetrics metricsOficial =
			FSC_CreditWorkspaceController.getWorkspaceMetrics('OFICIAL');

		FSC_CreditWorkspaceController.WorkspaceMetrics metricsComite =
			FSC_CreditWorkspaceController.getWorkspaceMetrics('COMITE');

		FSC_CreditWorkspaceController.WorkspaceMetrics metricsFormalizacion =
			FSC_CreditWorkspaceController.getWorkspaceMetrics('FORMALIZACION');

		FSC_CreditWorkspaceController.WorkspaceMetrics metricsExcepciones =
			FSC_CreditWorkspaceController.getWorkspaceMetrics('EXCEPCIONES');

		FSC_CreditWorkspaceController.WorkspaceMetrics metricsReal =
			FSC_CreditWorkspaceController.getWorkspaceMetrics('');
		Test.stopTest();

		Assert.isNotNull(metricsAdmin, 'Las métricas admin no deben ser nulas');
		Assert.isNotNull(metricsAnalista, 'Las métricas analista no deben ser nulas');
		Assert.isNotNull(metricsOficial, 'Las métricas oficial no deben ser nulas');
		Assert.isNotNull(metricsComite, 'Las métricas comite no deben ser nulas');
		Assert.isNotNull(metricsFormalizacion, 'Las métricas formalizacion no deben ser nulas');
		Assert.isNotNull(metricsExcepciones, 'Las métricas excepciones no deben ser nulas');
		Assert.isTrue(metricsAdmin.montoTotalCartera >= 2000000, 'El monto total debe sumar las solicitudes activas');
		Assert.isTrue(metricsAdmin.canGenerateActasComite, 'Admin en vista global debe poder generar actas');
		Assert.isTrue(metricsComite.canGenerateActasComite, 'Rol simulado Comité debe poder generar actas');
		Assert.isTrue(metricsAnalista.canGenerateActasComite, 'Rol simulado Analista debe poder generar actas');
		Assert.isFalse(metricsOficial.canGenerateActasComite, 'Rol simulado Oficial no debe ver el botón de actas');
		Assert.isNotNull(
			FSC_CreditWorkspaceController.checkCanGenerateActasComite(UserInfo.getUserId(), false, 'REAL_USER'),
			'La verificación de acceso real por SetupEntityAccess debe retornar un booleano válido'
		);
	}

	@IsTest
	static void testGetCreditApplicationsAllTabs() {
		Test.startTest();
		List<FSC_CreditWorkspaceController.CreditApplicationRow> allRows =
			FSC_CreditWorkspaceController.getCreditApplications('todos', '', 'ADMIN_ALL');

		List<FSC_CreditWorkspaceController.CreditApplicationRow> excRows =
			FSC_CreditWorkspaceController.getCreditApplications('excepciones', '', 'EXCEPCIONES');

		List<FSC_CreditWorkspaceController.CreditApplicationRow> analisisRows =
			FSC_CreditWorkspaceController.getCreditApplications('analisis', 'Workspace', 'ANALISTA');

		List<FSC_CreditWorkspaceController.CreditApplicationRow> comiteRows =
			FSC_CreditWorkspaceController.getCreditApplications('comite', '', 'COMITE');

		List<FSC_CreditWorkspaceController.CreditApplicationRow> formalizacionRows =
			FSC_CreditWorkspaceController.getCreditApplications('formalizacion', '', 'FORMALIZACION');

		List<FSC_CreditWorkspaceController.CreditApplicationRow> recepcionRows =
			FSC_CreditWorkspaceController.getCreditApplications('recepcion', '', 'OFICIAL');

		List<FSC_CreditWorkspaceController.CreditApplicationRow> pagaresRows =
			FSC_CreditWorkspaceController.getCreditApplications('pagares', '', 'FORMALIZACION');

		List<FSC_CreditWorkspaceController.CreditApplicationRow> firmasRows =
			FSC_CreditWorkspaceController.getCreditApplications('firmas', '', 'FORMALIZACION');

		List<FSC_CreditWorkspaceController.CreditApplicationRow> desembolsoRows =
			FSC_CreditWorkspaceController.getCreditApplications('desembolso', '', 'FORMALIZACION');

		List<FSC_CreditWorkspaceController.CreditApplicationRow> finalizadasRows =
			FSC_CreditWorkspaceController.getCreditApplications('finalizadas', '', 'ADMIN_ALL');
		Test.stopTest();

		Assert.isFalse(allRows.isEmpty(), 'Debe retornar filas en la pestaña general');
		Assert.isFalse(excRows.isEmpty(), 'Debe retornar solicitudes con excepción');
		Assert.isFalse(analisisRows.isEmpty(), 'Debe filtrar por texto y por subestado análisis');
		Assert.isFalse(comiteRows.isEmpty(), 'Debe retornar solicitudes de comité');
		FSC_Excepcion__c excObs = [
			SELECT FSC_Solicitud_Prestamo__c FROM FSC_Excepcion__c WHERE FSC_Estado__c = 'Observada' LIMIT 1
		];
		Set<Id> comiteIds = new Set<Id>();
		for (FSC_CreditWorkspaceController.CreditApplicationRow r : comiteRows) {
			comiteIds.add(r.recordId);
		}
		Assert.isFalse(
			comiteIds.contains(excObs.FSC_Solicitud_Prestamo__c),
			'SOL-0431: Una solicitud cuya excepción fue devuelta (Observada) no debe aparecer en Excepciones & Comités'
		);
		Assert.isFalse(formalizacionRows.isEmpty(), 'Debe retornar solicitudes de formalizacion');
		Assert.isFalse(recepcionRows.isEmpty(), 'Debe retornar solicitudes de recepción');
		Assert.isFalse(pagaresRows.isEmpty(), 'Debe retornar solicitudes de pagarés');
		Assert.isFalse(firmasRows.isEmpty(), 'Debe retornar solicitudes de firmas');
		Assert.isFalse(desembolsoRows.isEmpty(), 'Debe retornar solicitudes de desembolso');
		Assert.isFalse(finalizadasRows.isEmpty(), 'Debe retornar solicitudes finalizadas');
	}

	@IsTest
	static void testGetCreditApplicationsMisCasosAndAprobaciones() {
		Test.startTest();
		List<FSC_CreditWorkspaceController.CreditApplicationRow> misCasosAdmin =
			FSC_CreditWorkspaceController.getCreditApplications('mis_casos', '', 'ADMIN_ALL');

		List<FSC_CreditWorkspaceController.CreditApplicationRow> misCasosOficial =
			FSC_CreditWorkspaceController.getCreditApplications('mis_casos', '', 'OFICIAL');

		List<FSC_CreditWorkspaceController.CreditApplicationRow> misCasosAnalista =
			FSC_CreditWorkspaceController.getCreditApplications('mis_casos', '', 'ANALISTA');

		List<FSC_CreditWorkspaceController.CreditApplicationRow> misCasosReal =
			FSC_CreditWorkspaceController.getCreditApplications('mis_casos', '', '');

		List<FSC_CreditWorkspaceController.CreditApplicationRow> aprobacionesAdmin =
			FSC_CreditWorkspaceController.getCreditApplications('aprobaciones', '', 'ADMIN_ALL');

		List<FSC_CreditWorkspaceController.CreditApplicationRow> aprobacionesUser =
			FSC_CreditWorkspaceController.getCreditApplications('aprobaciones', '', '');
		Test.stopTest();

		Assert.isFalse(misCasosAdmin.isEmpty(), 'Admin en modo ALL debe ver casos activos');
		Assert.isNotNull(misCasosOficial, 'Oficial no debe ser nulo');
		Assert.isFalse(misCasosAnalista.isEmpty(), 'Analista debe ver sus casos asignados');
		Assert.isFalse(misCasosReal.isEmpty(), 'Usuario real debe ver sus casos asignados');
		Assert.isNotNull(aprobacionesAdmin, 'Aprobaciones admin no debe ser nulo');
		Assert.isNotNull(aprobacionesUser, 'Aprobaciones user no debe ser nulo');

		Assert.isTrue(
			FSC_CreditWorkspaceController.isCommitteeApprovalStep('FSC_InstanciasAprobacionCredito', 'SubgerenteOGerente'),
			'Instancia de Gerencia/Subgerencia debe clasificarse como aprobación de Comité'
		);
		Assert.isTrue(
			FSC_CreditWorkspaceController.isCommitteeApprovalStep('FSC_ComiteDeCredito', 'FSC_StepComiteDeCredito'),
			'Proceso Comité de Crédito debe clasificarse como aprobación de Comité'
		);
		Assert.isFalse(
			FSC_CreditWorkspaceController.isCommitteeApprovalStep('FSC_InstanciasAprobacionCredito', 'Analista'),
			'El paso de Analista de Crédito no debe mostrarse en aprobaciones de Comité'
		);
		Assert.isFalse(
			FSC_CreditWorkspaceController.isCommitteeApprovalStep('FSC_ExcepcionesDeCredito', 'FSC_GerenteAnalisisCreditosPersonales'),
			'Las excepciones de crédito no deben mostrarse en la pestaña de aprobaciones de Comité'
		);
		Assert.isFalse(
			FSC_CreditWorkspaceController.isCommitteeApprovalStep('FSC_Excepcion_Buro', 'Revision'),
			'Las excepciones de buró no deben mostrarse en la pestaña de aprobaciones de Comité'
		);
	}

	@IsTest
	static void testProcessApprovalDecisionValidation() {
		FSC_Excepcion__c exc = [
			SELECT Id, FSC_Solicitud_Prestamo__c
			FROM FSC_Excepcion__c
			WHERE FSC_Estado__c = 'Pendiente'
			AND FSC_Solicitud_Prestamo__r.FSC_Subestado__c = 'Recepción de documentos – Análisis'
			LIMIT 1
		];
		try {
			FSC_ExcepcionApprovalService.submit(exc.Id);
		} catch (Exception ignored) {
		}

		// Enviar también una solicitud a proceso de aprobación estándar si está activo
		ResidentialLoanApplication rlaBuro = [
			SELECT Id FROM ResidentialLoanApplication WHERE FSC_Subestado__c = 'En Motor Buró' LIMIT 1
		];
		try {
			Approval.ProcessSubmitRequest subReq = new Approval.ProcessSubmitRequest();
			subReq.setObjectId(rlaBuro.Id);
			subReq.setProcessDefinitionNameOrId('FSC_Excepcion_Buro');
			subReq.setSubmitterId(UserInfo.getUserId());
			subReq.setComments('Prueba cobertura buró');
			Approval.process(subReq);
		} catch (Exception ignored) {
		}

		// Enviar también una solicitud a Comité de Crédito (con adhoc approver = usuario actual) para cubrir pendingCommitteeRlaIds y Approve
		ResidentialLoanApplication rlaComiteSub = [
			SELECT Id FROM ResidentialLoanApplication
			WHERE FSC_DebeRevisarComite__c = true AND FSC_Subestado__c = 'Análisis de crédito'
			LIMIT 1
		];
		try {
			Approval.ProcessSubmitRequest comReq = new Approval.ProcessSubmitRequest();
			comReq.setObjectId(rlaComiteSub.Id);
			comReq.setProcessDefinitionNameOrId('FSC_ComiteDeCredito');
			comReq.setSubmitterId(UserInfo.getUserId());
			comReq.setNextApproverIds(new List<Id>{ UserInfo.getUserId() });
			comReq.setComments('Prueba cobertura comité');
			Approval.process(comReq);
		} catch (Exception ignored) {
		}

		Test.startTest();
		List<FSC_CreditWorkspaceController.CreditApplicationRow> comiteWithWorkitem =
			FSC_CreditWorkspaceController.getCreditApplications('comite', '', 'ADMIN_ALL');
		List<FSC_CreditWorkspaceController.CreditApplicationRow> aprobacionesWithoutExc =
			FSC_CreditWorkspaceController.getCreditApplications('aprobaciones', '', 'ADMIN_ALL');
		List<FSC_CreditWorkspaceController.CreditApplicationRow> aprobacionesRealUser =
			FSC_CreditWorkspaceController.getCreditApplications('aprobaciones', '', '');
		FSC_CreditWorkspaceController.WorkspaceMetrics metricsWithWi =
			FSC_CreditWorkspaceController.getWorkspaceMetrics('ADMIN_ALL');
		FSC_CreditWorkspaceController.WorkspaceMetrics metricsRealWi =
			FSC_CreditWorkspaceController.getWorkspaceMetrics('');

		// Verificar separación SOL-0430: la solicitud con excepción hija NO debe salir en 'aprobaciones' y SÍ en 'comite'
		Set<Id> aprobacionRlaIds = new Set<Id>();
		for (FSC_CreditWorkspaceController.CreditApplicationRow r : aprobacionesWithoutExc) {
			aprobacionRlaIds.add(r.recordId);
		}
		Assert.isFalse(
			aprobacionRlaIds.contains(exc.FSC_Solicitud_Prestamo__c),
			'SOL-0430: Solicitud con excepción pendiente no debe aparecer en la pestaña Mis Aprobaciones Pendientes'
		);

		List<ProcessInstanceWorkitem> wiExcList = [
			SELECT Id FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId = :exc.Id LIMIT 1
		];
		if (!wiExcList.isEmpty()) {
			String msgReject = FSC_CreditWorkspaceController.processApprovalDecision(
				wiExcList[0].Id,
				'Reject',
				'Rechazo de prueba desde bandeja'
			);
			Assert.areEqual('Rechazado exitosamente', msgReject);
		}

		List<ProcessInstanceWorkitem> wiComiteList = [
			SELECT Id FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId = :rlaComiteSub.Id LIMIT 1
		];
		if (!wiComiteList.isEmpty()) {
			Assert.isTrue(
				aprobacionRlaIds.contains(rlaComiteSub.Id),
				'SOL-0430: Solicitud en proceso de Comité de Crédito debe aparecer en Mis Aprobaciones Pendientes'
			);
			String msgApprove = FSC_CreditWorkspaceController.processApprovalDecision(
				wiComiteList[0].Id,
				'Approve',
				'Aprobación de comité desde bandeja'
			);
			Assert.areEqual('Aprobado exitosamente', msgApprove);
		}

		try {
			FSC_CreditWorkspaceController.processApprovalDecision(null, 'Approve', 'Comentario prueba');
			Assert.fail('Debió lanzar excepción por workitemId nulo');
		} catch (AuraHandledException e) {
			Assert.isNotNull(e.getMessage());
		}

		try {
			FSC_CreditWorkspaceController.processApprovalDecision('04i000000000001AAA', 'AccionInvalida', 'Comentario prueba');
			Assert.fail('Debió lanzar excepción por acción inválida');
		} catch (AuraHandledException e) {
			Assert.isNotNull(e.getMessage());
		}

		try {
			FSC_CreditWorkspaceController.processApprovalDecision('04i000000000001AAA', 'Reject', 'Intento rechazo id inexistente');
			Assert.fail('Debió lanzar excepción al procesar workitem inexistente');
		} catch (AuraHandledException e) {
			Assert.isNotNull(e.getMessage());
		}
		Test.stopTest();

		Assert.isNotNull(comiteWithWorkitem);
		Assert.isNotNull(aprobacionesWithoutExc);
		Assert.isNotNull(metricsWithWi);
	}

	@IsTest
	static void shouldIncludeOperacionesAndCapturaInMisCasosAndNotify() {
		Account acc = new Account(Name = 'Cliente Operaciones SOL0480');
		insert acc;

		ResidentialLoanApplication rlaCaptura = new ResidentialLoanApplication(
			Name = 'Crédito Captura SOL0480',
			AccountId = acc.Id,
			Status = 'En proceso',
			FSC_Subestado__c = 'Creación de crédito',
			FSC_UsuarioCaptura__c = UserInfo.getUserId(),
			FSC_Monto__c = 50000
		);
		ResidentialLoanApplication rlaDesembolso = new ResidentialLoanApplication(
			Name = 'Crédito Desembolso SOL0480',
			AccountId = acc.Id,
			Status = 'En proceso',
			FSC_Subestado__c = 'Desembolso',
			FSC_UsuarioOperaciones__c = UserInfo.getUserId(),
			FSC_Monto__c = 75000
		);

		ContentVersion cv1 = new ContentVersion(Title = 'Amortizacion', PathOnClient = 'amort.pdf', VersionData = Blob.valueOf('pdf1'));
		ContentVersion cv2 = new ContentVersion(Title = 'Recibo', PathOnClient = 'recibo.pdf', VersionData = Blob.valueOf('pdf2'));
		ContentVersion cv3 = new ContentVersion(Title = 'Descarte', PathOnClient = 'desc.pdf', VersionData = Blob.valueOf('pdf3'));
		insert new List<ContentVersion>{ cv1, cv2, cv3 };
		Map<Id, ContentVersion> cvMap = new Map<Id, ContentVersion>([
			SELECT Id, ContentDocumentId FROM ContentVersion WHERE Id IN :new List<Id>{ cv1.Id, cv2.Id, cv3.Id }
		]);

		Test.startTest();
		insert new List<ResidentialLoanApplication>{ rlaCaptura, rlaDesembolso };
		List<FSC_CreditWorkspaceController.CreditApplicationRow> misCasos =
			FSC_CreditWorkspaceController.getCreditApplications('mis_casos', '', null);
		FSC_CreditWorkspaceController.WorkspaceMetrics metrics =
			FSC_CreditWorkspaceController.getWorkspaceMetrics(null);

		update new ResidentialLoanApplication(
			Id = rlaDesembolso.Id,
			FSC_FormaDeDesembolso__c = 'Cheque de administracion',
			FSC_NumeroPrestamoAbanks__c = 'PREST-0480'
		);
		update new ResidentialLoanApplication(
			Id = rlaCaptura.Id,
			FSC_FormaDeDesembolso__c = 'Cheque de administracion'
		);
		FSC_CapturaOperacionesService.testBypassPermissions = true;
		Map<String, Object> ctx = FSC_CapturaOperacionesService.contexto(rlaDesembolso.Id);
		List<Map<String, String>> opciones = FSC_CapturaOperacionesService.opcionesReasignacion(rlaDesembolso.Id);
		FSC_CapturaOperacionesService.guardarCaptura(rlaCaptura.Id, 'PREST-CAP-0480', true, true, true);
		FSC_CapturaOperacionesService.confirmarDesembolso(
			rlaDesembolso.Id,
			new List<Id>{ cvMap.get(cv1.Id).ContentDocumentId },
			new List<Id>{ cvMap.get(cv2.Id).ContentDocumentId }
		);
		FSC_CapturaOperacionesService.descartarArchivos(new List<Id>{ cvMap.get(cv3.Id).ContentDocumentId });
		FSC_CapturaOperacionesService.inicializarSolicitudesExistentes();
		FSC_CapturaOperacionesService.enviarNotificaciones(new Map<Id, Id>{ rlaDesembolso.Id => UserInfo.getUserId() });
		Test.stopTest();

		Assert.isNotNull(ctx);
		Assert.isNotNull(opciones);

		Map<Id, FSC_CreditWorkspaceController.CreditApplicationRow> byId =
			new Map<Id, FSC_CreditWorkspaceController.CreditApplicationRow>();
		for (FSC_CreditWorkspaceController.CreditApplicationRow row : misCasos) {
			byId.put(row.recordId, row);
		}

		Assert.isTrue(byId.containsKey(rlaCaptura.Id), 'Creación de crédito debe aparecer en mis_casos para FSC_UsuarioCaptura__c');
		Assert.isTrue(byId.containsKey(rlaDesembolso.Id), 'Desembolso debe aparecer en mis_casos para FSC_UsuarioOperaciones__c');
		Assert.areEqual(UserInfo.getName(), byId.get(rlaCaptura.Id).turnoActual);
		Assert.areEqual(UserInfo.getName(), byId.get(rlaDesembolso.Id).turnoActual);
		Assert.isTrue(byId.get(rlaDesembolso.Id).esAccionablePorUsuario);
		Assert.isTrue(metrics.misPendientesDirectos >= 2, 'Métricas deben contabilizar Captura y Operaciones');
		Assert.isTrue(!FSC_CapturaOperacionesService.notificacionesEnviadas.isEmpty(), 'Debe registrar envío de notificación al asignar Operaciones/Captura');
	}
}