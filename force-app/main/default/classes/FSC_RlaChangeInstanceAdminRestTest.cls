@IsTest
private class FSC_RlaChangeInstanceAdminRestTest {
	@IsTest
	static void validaParametrosRequeridosYManejaExcepciones() {
		RestContext.response = new RestResponse();
		RestRequest req = new RestRequest();
		req.httpMethod = 'POST';
		req.requestURI = '/services/apexrest/fsc/rla-approval-admin/change-instance';

		req.requestBody = Blob.valueOf('{}');
		RestContext.request = req;
		FSC_RlaChangeInstanceAdminRest.changeInstance();
		Assert.areEqual(400, RestContext.response.statusCode);

		req.requestBody = Blob.valueOf('{"residentialLoanApplicationId":"' + UserInfo.getUserId() + '"}');
		RestContext.request = req;
		FSC_RlaChangeInstanceAdminRest.changeInstance();
		Assert.areEqual(400, RestContext.response.statusCode);

		req.requestBody = Blob.valueOf(
			'{"residentialLoanApplicationId":"' + UserInfo.getUserId() + '","nuevaInstancia":"Comité II","motivo":""}'
		);
		RestContext.request = req;
		FSC_RlaChangeInstanceAdminRest.changeInstance();
		Assert.areEqual(400, RestContext.response.statusCode);

		// Con un Id que no corresponde a RLA lanza excepción controlada y responde 500
		req.requestBody = Blob.valueOf(
			'{"residentialLoanApplicationId":"' + UserInfo.getUserId() + '","nuevaInstancia":"Comité II","motivo":"Ajuste gerencial"}'
		);
		RestContext.request = req;
		FSC_RlaChangeInstanceAdminRest.changeInstance();
		Assert.areEqual(500, RestContext.response.statusCode);
	}
}
