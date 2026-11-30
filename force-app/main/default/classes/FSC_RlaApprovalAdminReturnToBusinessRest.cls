@RestResource(urlMapping='/fsc/rla-approval-admin/return-to-business')
global without sharing class FSC_RlaApprovalAdminReturnToBusinessRest {
	global class RequestPayload {
		public Id residentialLoanApplicationId;
		public String motivo;
		public String permisoOrigen;
		public Id ejecutorUserId;
	}

	global class ResponsePayload {
		public Boolean success;
		public String message;
	}

	@HttpPost
	global static void returnToBusiness() {
		RestResponse res = RestContext.response;
		ResponsePayload payload = new ResponsePayload();

		try {
			RequestPayload req = (RequestPayload) JSON.deserialize(RestContext.request.requestBody.toString(), RequestPayload.class);

			if (req == null || req.residentialLoanApplicationId == null) {
				res.statusCode = 400;
				payload.success = false;
				payload.message = 'Solicitud requerida.';
			} else if (String.isBlank(req.motivo)) {
				res.statusCode = 400;
				payload.success = false;
				payload.message = 'Motivo requerido.';
			} else {
				FSC_RlaApprovalAdminService.returnToBusiness(
					req.residentialLoanApplicationId,
					req.motivo,
					req.permisoOrigen,
					req.ejecutorUserId
				);
				res.statusCode = 200;
				payload.success = true;
				payload.message = 'OK';
			}
		} catch (Exception ex) {
			res.statusCode = 500;
			payload.success = false;
			payload.message = ex.getMessage();
		}

		res.responseBody = Blob.valueOf(JSON.serialize(payload));
	}
}