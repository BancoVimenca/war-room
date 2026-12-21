public with sharing class FSC_RlaApprovalAdminClient {
	@TestVisible
	private static final String NAMED_CREDENTIAL = 'FSC_RlaApprovalAdmin';
	private static final String SUPERVISOR_ENDPOINT = 'callout:' + NAMED_CREDENTIAL + '/services/apexrest/fsc/rla-approval-admin/supervisor-review';
	private static final String RETURN_TO_BUSINESS_ENDPOINT =
		'callout:' +
		NAMED_CREDENTIAL +
		'/services/apexrest/fsc/rla-approval-admin/return-to-business';
	private static final String RETURN_TO_ANALYST_ENDPOINT =
		'callout:' +
		NAMED_CREDENTIAL +
		'/services/apexrest/fsc/rla-approval-admin/return-to-analyst';
	private static final String UPDATE_FORMA_DESEMBOLSO_ENDPOINT =
		'callout:' +
		NAMED_CREDENTIAL +
		'/services/apexrest/fsc/rla-approval-admin/update-forma-desembolso';
	private static final String CLIENT_DECISION_ENDPOINT =
		'callout:' +
		NAMED_CREDENTIAL +
		'/services/apexrest/fsc/rla-approval-admin/client-decision';
	private static final String CHANGE_INSTANCE_ENDPOINT =
		'callout:' +
		NAMED_CREDENTIAL +
		'/services/apexrest/fsc/rla-approval-admin/change-instance';

	public static void sendToSupervisor(Id residentialLoanApplicationId) {
		if (residentialLoanApplicationId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}

		sendRequest(
			SUPERVISOR_ENDPOINT,
			new RequestPayload(residentialLoanApplicationId, null, null),
			'No se pudo ejecutar el fallback tecnico para enviar a Supervisor.'
		);
	}

	public static void reassignApproval(Id residentialLoanApplicationId, Id newActorId) {
		if (residentialLoanApplicationId == null || newActorId == null) {
			throw new AuraHandledException('Solicitud y nuevo aprobador requeridos.');
		}
		sendRequest(
			SUPERVISOR_ENDPOINT,
			JSON.serialize(new Map<String, Id>{ 'residentialLoanApplicationId' => residentialLoanApplicationId, 'newActorId' => newActorId }),
			'No se pudo reasignar el proceso de aprobación como administrador.'
		);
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

		sendRequest(
			RETURN_TO_ANALYST_ENDPOINT,
			new RequestPayload(residentialLoanApplicationId, motivo, null),
			'No se pudo ejecutar el fallback tecnico para devolver a Analista.'
		);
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

		RequestPayload reqPayload = new RequestPayload(residentialLoanApplicationId, motivo, permisoOrigen);
		reqPayload.ejecutorUserId = ejecutorUserId != null ? ejecutorUserId : UserInfo.getUserId();
		sendRequest(
			RETURN_TO_BUSINESS_ENDPOINT,
			reqPayload,
			'No se pudo ejecutar el fallback tecnico para devolver a Oficial.'
		);
	}

	public static void updateFormaDeDesembolso(Id residentialLoanApplicationId, String formaDeDesembolso) {
		if (residentialLoanApplicationId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}
		if (String.isBlank(formaDeDesembolso)) {
			throw new AuraHandledException('Forma de desembolso requerida.');
		}

		sendRequest(
			UPDATE_FORMA_DESEMBOLSO_ENDPOINT,
			new RequestPayload(residentialLoanApplicationId, null, null, formaDeDesembolso),
			'No se pudo ejecutar el fallback tecnico para guardar la forma de desembolso.'
		);
	}

	public static void clienteAceptaCondicion(Id residentialLoanApplicationId, String comentarioAuditoria) {
		sendClientDecision(
			residentialLoanApplicationId,
			FSC_RlaApprovalAdminService.ACCION_CLIENTE_ACEPTA,
			comentarioAuditoria,
			'No se pudo ejecutar el fallback tecnico para registrar la aceptacion del cliente.'
		);
	}

	public static void clienteRechazaCondicion(Id residentialLoanApplicationId, String comentarioAuditoria) {
		sendClientDecision(
			residentialLoanApplicationId,
			FSC_RlaApprovalAdminService.ACCION_CLIENTE_RECHAZA,
			comentarioAuditoria,
			'No se pudo ejecutar el fallback tecnico para registrar el rechazo del cliente.'
		);
	}

	public static void changeCreditInstance(Id residentialLoanApplicationId, String nuevaInstancia, String motivo, Id ejecutorUserId) {
		if (residentialLoanApplicationId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}
		if (String.isBlank(nuevaInstancia)) {
			throw new AuraHandledException('Debe seleccionar la nueva instancia o comité.');
		}
		if (String.isBlank(motivo)) {
			throw new AuraHandledException('Motivo requerido.');
		}
		Map<String, Object> body = new Map<String, Object>{
			'residentialLoanApplicationId' => residentialLoanApplicationId,
			'nuevaInstancia' => nuevaInstancia.trim(),
			'motivo' => motivo.trim(),
			'ejecutorUserId' => ejecutorUserId != null ? ejecutorUserId : UserInfo.getUserId()
		};
		sendRequest(
			CHANGE_INSTANCE_ENDPOINT,
			JSON.serialize(body),
			'No se pudo cambiar el comité o instancia de aprobación como administrador.'
		);
	}

	private static void sendClientDecision(Id residentialLoanApplicationId, String accion, String comentarioAuditoria, String baseErrorMessage) {
		if (residentialLoanApplicationId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}

		sendRequest(
			CLIENT_DECISION_ENDPOINT,
			JSON.serialize(new ClientDecisionPayload(residentialLoanApplicationId, accion, comentarioAuditoria)),
			baseErrorMessage
		);
	}

	private static void sendRequest(String endpoint, RequestPayload payload, String baseErrorMessage) {
		sendRequest(endpoint, JSON.serialize(payload), baseErrorMessage);
	}

	private static void sendRequest(String endpoint, String body, String baseErrorMessage) {
		HttpRequest req = new HttpRequest();
		req.setEndpoint(endpoint);
		req.setMethod('POST');
		req.setHeader('Content-Type', 'application/json');
		req.setTimeout(120000);
		req.setBody(body);

		HttpResponse res;
		try {
			res = new Http().send(req);
		} catch (Exception ex) {
			throw new AuraHandledException(
				baseErrorMessage + ' ' + 'Verifica la configuracion del Named Credential legado ' + NAMED_CREDENTIAL + '. ' + ex.getMessage()
			);
		}

		if (res.getStatusCode() < 200 || res.getStatusCode() >= 300) {
			throw new AuraHandledException(buildResponseError(res, baseErrorMessage));
		}
	}

	private static String buildResponseError(HttpResponse res, String baseErrorMessage) {
		String responseBody = res == null ? null : res.getBody();
		String message = String.isBlank(responseBody) ? baseErrorMessage : responseBody;

		return baseErrorMessage + ' ' + message;
	}

	private class RequestPayload {
		public Id residentialLoanApplicationId;
		public String motivo;
		public String permisoOrigen;
		public String formaDeDesembolso;
		public Id ejecutorUserId;

		RequestPayload(Id residentialLoanApplicationId, String motivo, String permisoOrigen) {
			this(residentialLoanApplicationId, motivo, permisoOrigen, null);
		}

		RequestPayload(Id residentialLoanApplicationId, String motivo, String permisoOrigen, String formaDeDesembolso) {
			this.residentialLoanApplicationId = residentialLoanApplicationId;
			this.motivo = motivo;
			this.permisoOrigen = permisoOrigen;
			this.formaDeDesembolso = formaDeDesembolso;
		}
	}

	private class ClientDecisionPayload {
		public Id residentialLoanApplicationId;
		public String accion;
		public String comentarioAuditoria;

		ClientDecisionPayload(Id residentialLoanApplicationId, String accion, String comentarioAuditoria) {
			this.residentialLoanApplicationId = residentialLoanApplicationId;
			this.accion = accion;
			this.comentarioAuditoria = comentarioAuditoria;
		}
	}
}