@IsTest
private class FSC_RlaApprovalAdminClientTest {
	private class SuccessMock implements HttpCalloutMock {
		private String expectedReason;

		SuccessMock() {
		}

		SuccessMock(String expectedReason) {
			this.expectedReason = expectedReason;
		}

		public HttpResponse respond(HttpRequest req) {
			if (expectedReason != null) {
				Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(req.getBody());
				Assert.areEqual(expectedReason, payload.get('motivo'), 'Debe enviar el motivo completo sin recortarlo.');
			}
			System.assertEquals('POST', req.getMethod());
			System.assert(req.getEndpoint().contains('callout:' + FSC_RlaApprovalAdminClient.NAMED_CREDENTIAL));

			HttpResponse res = new HttpResponse();
			res.setStatusCode(200);
			res.setBody('{"success":true,"message":"OK"}');
			return res;
		}
	}

	private class FailureMock implements HttpCalloutMock {
		public HttpResponse respond(HttpRequest req) {
			HttpResponse res = new HttpResponse();
			res.setStatusCode(500);
			res.setBody('{"success":false,"message":"fallo tecnico"}');
			return res;
		}
	}

	@IsTest
	static void sendToSupervisor_callsNamedCredential() {
		Test.setMock(HttpCalloutMock.class, new SuccessMock());

		Test.startTest();
		FSC_RlaApprovalAdminClient.sendToSupervisor(UserInfo.getUserId());
		Test.stopTest();
	}

	@IsTest
	static void sendToSupervisor_throwsOnHttpFailure() {
		Test.setMock(HttpCalloutMock.class, new FailureMock());

		Boolean thrown = false;
		Test.startTest();
		try {
			FSC_RlaApprovalAdminClient.sendToSupervisor(UserInfo.getUserId());
		} catch (AuraHandledException ex) {
			thrown = true;
			System.assert(String.isNotBlank(ex.getMessage()));
		}
		Test.stopTest();

		System.assertEquals(true, thrown);
	}

	@IsTest
	static void returnToAnalyst_callsNamedCredential() {
		Test.setMock(HttpCalloutMock.class, new SuccessMock(buildLongText(2000)));

		Test.startTest();
		FSC_RlaApprovalAdminClient.returnToAnalyst(UserInfo.getUserId(), buildLongText(2000));
		Test.stopTest();
	}

	@IsTest
	static void returnToAnalyst_throwsOnHttpFailure() {
		Test.setMock(HttpCalloutMock.class, new FailureMock());

		Boolean thrown = false;
		Test.startTest();
		try {
			FSC_RlaApprovalAdminClient.returnToAnalyst(UserInfo.getUserId(), 'motivo test');
		} catch (AuraHandledException ex) {
			thrown = true;
			System.assert(String.isNotBlank(ex.getMessage()));
		}
		Test.stopTest();

		System.assertEquals(true, thrown);
	}

	@IsTest
	static void returnToBusiness_callsNamedCredential() {
		Test.setMock(HttpCalloutMock.class, new SuccessMock(buildLongText(2000)));

		Test.startTest();
		FSC_RlaApprovalAdminClient.returnToBusiness(UserInfo.getUserId(), buildLongText(2000), 'FSC_CP_Supervisor');
		Test.stopTest();
	}

	@IsTest
	static void returnToBusiness_throwsOnHttpFailure() {
		Test.setMock(HttpCalloutMock.class, new FailureMock());

		Boolean thrown = false;
		Test.startTest();
		try {
			FSC_RlaApprovalAdminClient.returnToBusiness(UserInfo.getUserId(), 'motivo test', 'FSC_CP_Supervisor');
		} catch (AuraHandledException ex) {
			thrown = true;
			System.assert(String.isNotBlank(ex.getMessage()));
		}
		Test.stopTest();

		System.assertEquals(true, thrown);
	}

	@IsTest
	static void updateFormaDeDesembolso_callsNamedCredential() {
		Test.setMock(HttpCalloutMock.class, new SuccessMock());

		Test.startTest();
		FSC_RlaApprovalAdminClient.updateFormaDeDesembolso(UserInfo.getUserId(), 'Cuenta de ahorro');
		Test.stopTest();
	}

	private class ClientDecisionMock implements HttpCalloutMock {
		private String accionEsperada;

		ClientDecisionMock(String accionEsperada) {
			this.accionEsperada = accionEsperada;
		}

		public HttpResponse respond(HttpRequest req) {
			System.assert(req.getEndpoint().endsWith('/services/apexrest/fsc/rla-approval-admin/client-decision'));
			Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(req.getBody());
			System.assertEquals(accionEsperada, body.get('accion'));
			System.assertEquals('auditoria', body.get('comentarioAuditoria'));

			HttpResponse res = new HttpResponse();
			res.setStatusCode(200);
			res.setBody('{"success":true,"message":"OK"}');
			return res;
		}
	}

	@IsTest
	static void clienteAceptaCondicion_enviaAccionYAuditoria() {
		Test.setMock(HttpCalloutMock.class, new ClientDecisionMock(FSC_RlaApprovalAdminService.ACCION_CLIENTE_ACEPTA));

		Test.startTest();
		FSC_RlaApprovalAdminClient.clienteAceptaCondicion(UserInfo.getUserId(), 'auditoria');
		Test.stopTest();
	}

	@IsTest
	static void clienteRechazaCondicion_enviaAccionYAuditoria() {
		Test.setMock(HttpCalloutMock.class, new ClientDecisionMock(FSC_RlaApprovalAdminService.ACCION_CLIENTE_RECHAZA));

		Test.startTest();
		FSC_RlaApprovalAdminClient.clienteRechazaCondicion(UserInfo.getUserId(), 'auditoria');
		Test.stopTest();
	}

	@IsTest
	static void clienteDecision_lanzaErrorEnFalloHttpOIdNulo() {
		Test.setMock(HttpCalloutMock.class, new FailureMock());

		Boolean thrown = false;
		Test.startTest();
		try {
			FSC_RlaApprovalAdminClient.clienteAceptaCondicion(UserInfo.getUserId(), 'auditoria');
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		Test.stopTest();
		System.assertEquals(true, thrown);

		thrown = false;
		try {
			FSC_RlaApprovalAdminClient.clienteRechazaCondicion(null, 'auditoria');
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		System.assertEquals(true, thrown);
	}

	@IsTest
	static void changeCreditInstance_callsNamedCredentialAndValidatesArgs() {
		Test.setMock(HttpCalloutMock.class, new SuccessMock('Motivo gerencial'));

		Test.startTest();
		FSC_RlaApprovalAdminClient.changeCreditInstance(UserInfo.getUserId(), 'Comité II', 'Motivo gerencial', UserInfo.getUserId());
		Test.stopTest();

		Integer fallos = 0;
		try {
			FSC_RlaApprovalAdminClient.changeCreditInstance(null, 'Comité II', 'Motivo', null);
		} catch (AuraHandledException ex) {
			fallos++;
		}
		try {
			FSC_RlaApprovalAdminClient.changeCreditInstance(UserInfo.getUserId(), '', 'Motivo', null);
		} catch (AuraHandledException ex) {
			fallos++;
		}
		try {
			FSC_RlaApprovalAdminClient.changeCreditInstance(UserInfo.getUserId(), 'Comité II', '', null);
		} catch (AuraHandledException ex) {
			fallos++;
		}
		Assert.areEqual(3, fallos);
	}

	@IsTest
	static void validatesRequiredArguments() {
		assertThrowsNullSupervisor();
		assertThrowsBlankAnalystReason();
		assertThrowsLongBusinessReason();
		assertThrowsBlankFormaDesembolso();
	}

	private static void assertThrowsNullSupervisor() {
		Boolean thrown = false;
		try {
			FSC_RlaApprovalAdminClient.sendToSupervisor(null);
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		System.assertEquals(true, thrown);
	}

	private static void assertThrowsBlankAnalystReason() {
		Boolean thrown = false;
		try {
			FSC_RlaApprovalAdminClient.returnToAnalyst(UserInfo.getUserId(), '');
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		System.assertEquals(true, thrown);
	}

	private static void assertThrowsLongBusinessReason() {
		Boolean thrown = false;
		try {
			FSC_RlaApprovalAdminClient.returnToBusiness(UserInfo.getUserId(), buildLongText(2001), 'FSC_CP_Supervisor');
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		System.assertEquals(true, thrown);
	}

	private static void assertThrowsBlankFormaDesembolso() {
		Boolean thrown = false;
		try {
			FSC_RlaApprovalAdminClient.updateFormaDeDesembolso(UserInfo.getUserId(), '');
		} catch (AuraHandledException ex) {
			thrown = true;
		}
		System.assertEquals(true, thrown);
	}

	private static String buildLongText(Integer length) {
		String value = '';
		for (Integer i = 0; i < length; i++) {
			value += 'x';
		}
		return value;
	}
}