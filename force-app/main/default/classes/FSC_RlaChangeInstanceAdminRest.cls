@RestResource(urlMapping='/fsc/rla-approval-admin/change-instance')
global without sharing class FSC_RlaChangeInstanceAdminRest {
	global class RequestPayload {
		public Id residentialLoanApplicationId;
		public String nuevaInstancia;
		public String motivo;
		public Id ejecutorUserId;
	}

	global class ResponsePayload {
		public Boolean success;
		public String message;
	}

	@HttpPost
	global static void changeInstance() {
		RestResponse res = RestContext.response;
		ResponsePayload payload = new ResponsePayload();

		try {
			RequestPayload req = (RequestPayload) JSON.deserialize(RestContext.request.requestBody.toString(), RequestPayload.class);

			if (req == null || req.residentialLoanApplicationId == null) {
				res.statusCode = 400;
				payload.success = false;
				payload.message = 'Solicitud requerida.';
			} else if (String.isBlank(req.nuevaInstancia)) {
				res.statusCode = 400;
				payload.success = false;
				payload.message = 'Debe seleccionar la nueva instancia o comité.';
			} else if (String.isBlank(req.motivo)) {
				res.statusCode = 400;
				payload.success = false;
				payload.message = 'Motivo requerido.';
			} else {
				FSC_InstanciasCreditoService.cambiarInstanciaManual(
					req.residentialLoanApplicationId,
					req.nuevaInstancia,
					req.motivo,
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
