public without sharing class FSC_RlaApprovalAdminService {
	private static final String RECALL_COMMENT = 'Proceso cancelado desde sistema.';
	private static final String PERMISO_ADMINISTRADOR = 'FSC_CP_Administrador';
	private static final String PERMISO_ANALISTA_CREDITO = 'FSC_CP_Analista_Credito';
	private static final String PERMISO_COMITE_CREDITO = 'FSC_CP_Comite_Credito';
	private static final String PERMISO_SUPERVISOR = 'FSC_CP_Supervisor';
	private static final String SUBESTADO_GENERACION_PAGARES = 'Generación de pagarés y plantillas';
	private static final String SUBESTADO_RECHAZADA_POR_CLIENTE = 'Rechazada por cliente';
	private static final String STATUS_CERRADA_PERDIDA = 'Cerrada Perdida';
	private static final Integer MAX_LONGITUD_COMENTARIO = 4000;
	public static final Integer DIAS_VIGENCIA_RETOMA = 45;
	private static final Integer MAX_LONGITUD_MOTIVO_RETOMA = 900;
	private static final String STATUS_EN_PROCESO = 'En proceso';
	private static final String SUBESTADO_RECEPCION_ANALISIS = 'Recepci\u00F3n de documentos \u2013 An\u00E1lisis';
	private static final String SUBESTADO_RECHAZADO_PLA = 'Rechazado por PLA';
	private static final String RESULTADO_BURO_REFERIDO = 'Referido';
	private static final String RESULTADO_LISTAS_COINCIDENCIA = 'Coincidencia';
	public static final String ACCION_CLIENTE_ACEPTA = 'ACEPTA';
	public static final String ACCION_CLIENTE_RECHAZA = 'RECHAZA';
	@TestVisible
	private static Boolean testForceRemoveFailure = false;

	public static void sendToSupervisor(Id residentialLoanApplicationId) {
		if (residentialLoanApplicationId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}

		if (FSC_InstanciasCreditoService.reasignarAnalisis(residentialLoanApplicationId, true, null))
			return;
		recallApproval(residentialLoanApplicationId);
		markSupervisorReview(residentialLoanApplicationId);
	}

	public static void returnToAnalyst(Id residentialLoanApplicationId, String motivo) {
		if (residentialLoanApplicationId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}
		if (String.isBlank(motivo)) {
			throw new AuraHandledException('Motivo requerido.');
		}
		if (motivo.length() > 2000) {
			throw new AuraHandledException('Motivo excede 2000 caracteres.');
		}

		if (FSC_InstanciasCreditoService.reasignarAnalisis(residentialLoanApplicationId, false, motivo))
			return;
		recallApproval(residentialLoanApplicationId);
		markReturnToAnalyst(residentialLoanApplicationId, motivo);
		ResidentialLoanApplication solicitud = [
			SELECT FSC_InstanciaAprobacion__c
			FROM ResidentialLoanApplication
			WHERE Id = :residentialLoanApplicationId
		];
		if (String.isNotBlank(solicitud.FSC_InstanciaAprobacion__c)) {
			FSC_InstanciasCreditoService.Entrada entrada = new FSC_InstanciasCreditoService.Entrada();
			entrada.solicitudId = residentialLoanApplicationId;
			FSC_InstanciasCreditoService.iniciar(new List<FSC_InstanciasCreditoService.Entrada>{ entrada });
		}
	}

	public static void returnToBusiness(Id residentialLoanApplicationId, String motivo, String permisoOrigen) {
		returnToBusiness(residentialLoanApplicationId, motivo, permisoOrigen, UserInfo.getUserId());
	}

	public static void returnToBusiness(Id residentialLoanApplicationId, String motivo, String permisoOrigen, Id ejecutorUserId) {
		if (residentialLoanApplicationId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}
		if (String.isBlank(motivo)) {
			throw new AuraHandledException('Motivo requerido.');
		}
		if (motivo.length() > 2000) {
			throw new AuraHandledException('Motivo excede 2000 caracteres.');
		}
		validarPermisoOrigenDevolucion(permisoOrigen);

		Id actorId = ejecutorUserId != null ? ejecutorUserId : UserInfo.getUserId();
		String comentarioAuditoria = 'Devuelto a Oficial de Negocio (' + obtenerEtiquetaRol(permisoOrigen) + '): ' + motivo.trim();
		recallApproval(residentialLoanApplicationId, comentarioAuditoria);
		Integer nuevoConteo = FSC_DevolucionesCreditoAuditController.registrarDevolucionAOficial(
			residentialLoanApplicationId,
			motivo,
			permisoOrigen,
			actorId
		);
		markReturnToBusiness(residentialLoanApplicationId, motivo, permisoOrigen, nuevoConteo);
		FSC_ReturnToBusinessNotifier.notifyOwner(residentialLoanApplicationId, motivo, permisoOrigen);
	}

	public static void ejecutarDecisionCliente(Id residentialLoanApplicationId, String accion, String comentarioAuditoria) {
		if (accion == ACCION_CLIENTE_ACEPTA) {
			clienteAceptaCondicion(residentialLoanApplicationId, comentarioAuditoria);
		} else if (accion == ACCION_CLIENTE_RECHAZA) {
			clienteRechazaCondicion(residentialLoanApplicationId, comentarioAuditoria);
		} else {
			throw new AuraHandledException('Acción de cliente no válida.');
		}
	}

	public static void clienteAceptaCondicion(Id residentialLoanApplicationId, String comentarioAuditoria) {
		if (residentialLoanApplicationId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}

		ResidentialLoanApplication solicitud = [
			SELECT FSC_CreditoAprobado__c, FSC_InstanciaAprobacion__c
			FROM ResidentialLoanApplication
			WHERE Id = :residentialLoanApplicationId
		];
		if (solicitud.FSC_CreditoAprobado__c && String.isNotBlank(solicitud.FSC_InstanciaAprobacion__c)) {
			update new ResidentialLoanApplication(Id = residentialLoanApplicationId, FSC_Subestado__c = SUBESTADO_GENERACION_PAGARES);
			return;
		}
		recallApproval(residentialLoanApplicationId, comentarioAuditoria);
		update new ResidentialLoanApplication(
			Id = residentialLoanApplicationId,
			FSC_Subestado__c = SUBESTADO_GENERACION_PAGARES,
			FSC_SolicitudAprobadaPorComite__c = true,
			FSC_FechaYHoraAprobacionComite__c = System.now()
		);
	}

	public static void clienteRechazaCondicion(Id residentialLoanApplicationId, String comentarioAuditoria) {
		if (residentialLoanApplicationId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}

		recallApproval(residentialLoanApplicationId, comentarioAuditoria);
		update new ResidentialLoanApplication(
			Id = residentialLoanApplicationId,
			Status = STATUS_CERRADA_PERDIDA,
			FSC_Subestado__c = SUBESTADO_RECHAZADA_POR_CLIENTE
		);
	}

	/**
	 * SOL-0386: Retoma una solicitud Cerrada Perdida (una sola vez y dentro de 45 dias del cierre) devolviendola a
	 * Recepcion de documentos - Analisis a cargo del Oficial de Negocios. La autorizacion del usuario se valida en el controlador.
	 */
	public static void retomarSolicitud(Id residentialLoanApplicationId, String motivo) {
		if (residentialLoanApplicationId == null) {
			throw buildError('Solicitud requerida.');
		}
		if (String.isBlank(motivo)) {
			throw buildError('Motivo de reapertura requerido.');
		}
		String motivoLimpio = motivo.trim();
		if (motivoLimpio.length() > MAX_LONGITUD_MOTIVO_RETOMA) {
			throw buildError('El motivo excede ' + MAX_LONGITUD_MOTIVO_RETOMA + ' caracteres.');
		}

		ResidentialLoanApplication solicitud = [
			SELECT
				Id,
				Status,
				FSC_Subestado__c,
				FSC_Resultado_Buro__c,
				FSC_Resultado_PEP_Listas__c,
				FSC_FechaCierrePerdida__c,
				FSC_SolicitudRetomada__c,
				OwnerId,
				CreatedById
			FROM ResidentialLoanApplication
			WHERE Id = :residentialLoanApplicationId
			LIMIT 1
			FOR UPDATE
		];
		validarElegibilidadRetoma(solicitud);

		// El oficial responsable conserva la solicitud; si su usuario esta inactivo vuelve al creador.
		Id responsableId = solicitud.OwnerId;
		if (responsableId == null || responsableId.getSObjectType() != User.SObjectType || [SELECT Id FROM User WHERE Id = :responsableId AND IsActive = TRUE].isEmpty()) {
			responsableId = solicitud.CreatedById;
		}

		if (![SELECT Id FROM ProcessInstanceWorkitem WHERE ProcessInstance.TargetObjectId = :residentialLoanApplicationId].isEmpty()) {
			recallApproval(residentialLoanApplicationId);
		}

		ResidentialLoanApplication cambio = new ResidentialLoanApplication(
			Id = residentialLoanApplicationId,
			Status = STATUS_EN_PROCESO,
			FSC_Subestado__c = SUBESTADO_RECEPCION_ANALISIS,
			OwnerId = responsableId,
			FSC_Doc_Completa_Analisis__c = false,
			FSC_DocumentacionValidadaAnalista__c = false,
			FSC_RevisionAnalistaCompleta__c = false,
			FSC_InstanciaAprobacion__c = null,
			FSC_InstanciaAsignadaManual__c = false,
			FSC_DebeRevisarSupervisor__c = false,
			FSC_DebeRevisarComite__c = false,
			FSC_Aprobado_con_Condiciones__c = false,
			FSC_SolicitudAprobadaPorComite__c = false,
			FSC_CreditoAprobado__c = false,
			FSC_MontoAprobado__c = null,
			FSC_PlazoMesesAprobado__c = null,
			FSC_TasaInteresAprobada__c = null,
			FSC_OtrasCondicionesComite__c = null,
			FSC_SolicitudRetomada__c = true,
			FSC_FechaRetomaSolicitud__c = System.now(),
			FSC_MotivoRetomaSolicitud__c = UserInfo.getName() + ' (' + UserInfo.getUserId() + '): ' + motivoLimpio
		);

		FSC_CreditoAprobadoLockService.iniciarRetomarSolicitud();
		try {
			update cambio;
		} finally {
			FSC_CreditoAprobadoLockService.finalizarRetomarSolicitud();
		}
	}

	@TestVisible
	private static void validarElegibilidadRetoma(ResidentialLoanApplication solicitud) {
		if (solicitud.Status != STATUS_CERRADA_PERDIDA) {
			throw buildError('Solo se puede retomar una solicitud en estado Cerrada Perdida.');
		}
		if (solicitud.FSC_SolicitudRetomada__c == true) {
			throw buildError('La solicitud ya fue retomada una vez; no se permite una segunda reapertura.');
		}
		if (solicitud.FSC_FechaCierrePerdida__c == null) {
			throw buildError('No existe fecha de cierre registrada; no es posible validar la vigencia de ' + DIAS_VIGENCIA_RETOMA + ' d\u00EDas.');
		}
		if (System.now() > solicitud.FSC_FechaCierrePerdida__c.addDays(DIAS_VIGENCIA_RETOMA)) {
			throw buildError('Venci\u00F3 el plazo de ' + DIAS_VIGENCIA_RETOMA + ' d\u00EDas para retomar la solicitud.');
		}
		if (solicitud.FSC_Subestado__c == SUBESTADO_RECHAZADO_PLA || solicitud.FSC_Resultado_PEP_Listas__c == RESULTADO_LISTAS_COINCIDENCIA) {
			throw buildError('No se puede retomar una solicitud rechazada por PLA / validaci\u00F3n de listas.');
		}
		if (solicitud.FSC_Resultado_Buro__c != RESULTADO_BURO_REFERIDO) {
			throw buildError('No se puede retomar: el dictamen de Bur\u00F3 no es Referido.');
		}
	}

	private static AuraHandledException buildError(String mensaje) {
		AuraHandledException error = new AuraHandledException(mensaje);
		error.setMessage(mensaje);
		return error;
	}

	@TestVisible
	public static Boolean isRecallPermissionIssue(String message) {
		String normalizedMessage = message == null ? '' : message.toLowerCase();

		return normalizedMessage.contains('insufficient access') ||
			normalizedMessage.contains('insufficient_access') ||
			normalizedMessage.contains('you do not have permission') ||
			normalizedMessage.contains('you don\'t have permission') ||
			normalizedMessage.contains('not allowed to recall') ||
			normalizedMessage.contains('cannot recall') ||
			normalizedMessage.contains('cant recall') ||
			normalizedMessage.contains('cannot remove') ||
			normalizedMessage.contains('cant remove') ||
			normalizedMessage.contains('recall');
	}

	@TestVisible
	private static void recallApproval(Id residentialLoanApplicationId) {
		recallApproval(residentialLoanApplicationId, null);
	}

	private static void recallApproval(Id residentialLoanApplicationId, String comentarioAuditoria) {
		List<ProcessInstanceWorkitem> workItems = [
			SELECT Id
			FROM ProcessInstanceWorkitem
			WHERE ProcessInstance.TargetObjectId = :residentialLoanApplicationId
			ORDER BY CreatedDate DESC
		];

		for (ProcessInstanceWorkitem wi : workItems) {
			removeWorkItem(wi.Id, comentarioAuditoria);
		}
	}

	@TestVisible
	private static String buildRecallComment(String comentarioAuditoria) {
		if (String.isBlank(comentarioAuditoria)) {
			return RECALL_COMMENT;
		}
		return (RECALL_COMMENT + ' ' + comentarioAuditoria.trim()).abbreviate(MAX_LONGITUD_COMENTARIO);
	}

	@TestVisible
	private static void removeWorkItem(Id workItemId) {
		removeWorkItem(workItemId, null);
	}

	private static void removeWorkItem(Id workItemId, String comentarioAuditoria) {
		Approval.ProcessWorkitemRequest req = new Approval.ProcessWorkitemRequest();
		req.setWorkitemId(workItemId);
		req.setAction('Removed');
		req.setComments(buildRecallComment(comentarioAuditoria));

		if (Test.isRunningTest() && testForceRemoveFailure) {
			throw buildRecallFailure(null);
		}

		Approval.ProcessResult result = Approval.process(req);
		if (!result.isSuccess()) {
			throw buildRecallFailure(result);
		}
	}

	@TestVisible
	private static void markSupervisorReview(Id residentialLoanApplicationId) {
		update new ResidentialLoanApplication(Id = residentialLoanApplicationId, FSC_DebeRevisarSupervisor__c = true);
	}

	@TestVisible
	private static void markReturnToAnalyst(Id residentialLoanApplicationId, String motivo) {
		update new ResidentialLoanApplication(
			Id = residentialLoanApplicationId,
			FSC_DebeRevisarSupervisor__c = false,
			FSC_DebeRevisarComite__c = false,
			FSC_ObservacionSupervisor__c = motivo
		);
	}

	@TestVisible
	private static void markReturnToBusiness(Id residentialLoanApplicationId, String motivo, String permisoOrigen) {
		markReturnToBusiness(residentialLoanApplicationId, motivo, permisoOrigen, null);
	}

	private static void markReturnToBusiness(Id residentialLoanApplicationId, String motivo, String permisoOrigen, Integer nuevoConteo) {
		validarPermisoOrigenDevolucion(permisoOrigen);
		ResidentialLoanApplication rlaUpd = new ResidentialLoanApplication(
			Id = residentialLoanApplicationId,
			FSC_InstanciaAprobacion__c = null,
			FSC_InstanciaAsignadaManual__c = false,
			FSC_RevisionAnalistaCompleta__c = false,
			FSC_DebeRevisarComite__c = false,
			FSC_DebeRevisarSupervisor__c = false,
			FSC_Doc_Completa_Analisis__c = false,
			FSC_DocumentacionValidadaAnalista__c = false,
			FSC_SubetapaAnalisis__c = 'Validación de Documentos',
			FSC_Subestado__c = 'Recepción de documentos – Análisis',
			FSC_FechaUltimaDevolucionAnalisis__c = System.now()
		);
		if (nuevoConteo != null && nuevoConteo > 0) {
			rlaUpd.FSC_CantidadDevolucionesAnalisis__c = nuevoConteo;
		}

		if (permisoOrigen == PERMISO_ANALISTA_CREDITO) {
			rlaUpd.FSC_ObservacionAnalistaDeCredito__c = motivo;
		} else if (permisoOrigen == PERMISO_SUPERVISOR) {
			rlaUpd.FSC_ObservacionSupervisor__c = motivo;
		} else if (permisoOrigen == PERMISO_COMITE_CREDITO) {
			rlaUpd.FSC_ObservacionesComite__c = motivo;
		} else if (permisoOrigen == PERMISO_ADMINISTRADOR) {
			rlaUpd.FSC_ObservacionAdministrador__c = motivo;
		}

		update rlaUpd;
	}

	private static void validarPermisoOrigenDevolucion(String permisoOrigen) {
		if (
			permisoOrigen != PERMISO_ANALISTA_CREDITO &&
			permisoOrigen != PERMISO_SUPERVISOR &&
			permisoOrigen != PERMISO_COMITE_CREDITO &&
			permisoOrigen != PERMISO_ADMINISTRADOR
		) {
			throw new AuraHandledException('Permiso personalizado de origen no válido.');
		}
	}

	private static String obtenerEtiquetaRol(String permisoOrigen) {
		if (permisoOrigen == PERMISO_ANALISTA_CREDITO) {
			return 'Analista de crédito';
		}
		if (permisoOrigen == PERMISO_SUPERVISOR) {
			return 'Supervisor';
		}
		if (permisoOrigen == PERMISO_COMITE_CREDITO) {
			return 'Comité de crédito';
		}
		return 'Administrador';
	}

	@TestVisible
	private static AuraHandledException buildRecallFailure(Approval.ProcessResult result) {
		List<String> errors = new List<String>();
		if (result != null && result.getErrors() != null) {
			for (Database.Error errorItem : result.getErrors()) {
				if (errorItem != null && String.isNotBlank(errorItem.getMessage())) {
					errors.add(errorItem.getMessage());
				}
			}
		}

		return new AuraHandledException(errors.isEmpty() ? 'No se pudo cancelar el proceso.' : String.join(errors, ' | '));
	}
}