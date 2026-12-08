public without sharing class FSC_GarantiaAnalisisValidator {
	public static final String MENSAJE_GARANTIA_REQUERIDA =
		'Debe registrar al menos una garantía antes de enviar la solicitud a Análisis de Crédito. Ingrese a la pestaña Relacionado > Garantías y cree la garantía correspondiente. Si el crédito es sin garantía real/prendaria, créela seleccionando A sola firma o Carta de compromiso o Firma solidaria o Pagaré.';
	private static final String SUBESTADO_ANALISIS_CREDITO = 'Análisis de crédito';
	private static final String SUBESTADO_RECEPCION_ANALISIS = 'Recepción de documentos – Análisis';

	public static Boolean tieneGarantiaValida(Id residentialLoanApplicationId) {
		if (residentialLoanApplicationId == null) {
			return false;
		}
		return obtenerSolicitudesConGarantiaValida(new Set<Id>{ residentialLoanApplicationId }).contains(residentialLoanApplicationId);
	}

	public static void validarParaEnvioAnalisis(Id residentialLoanApplicationId) {
		if (residentialLoanApplicationId == null) {
			return;
		}
		if (!tieneGarantiaValida(residentialLoanApplicationId)) {
			AuraHandledException ex = new AuraHandledException(MENSAJE_GARANTIA_REQUERIDA);
			ex.setMessage(MENSAJE_GARANTIA_REQUERIDA);
			throw ex;
		}
	}

	public static void validarTransicionAnalisis(
		List<ResidentialLoanApplication> nuevasSolicitudes,
		Map<Id, ResidentialLoanApplication> solicitudesAnteriores
	) {
		if (nuevasSolicitudes == null || nuevasSolicitudes.isEmpty() || solicitudesAnteriores == null || solicitudesAnteriores.isEmpty()) {
			return;
		}

		List<ResidentialLoanApplication> aValidar = new List<ResidentialLoanApplication>();
		Set<Id> idsAValidar = new Set<Id>();

		for (ResidentialLoanApplication rla : nuevasSolicitudes) {
			if (rla == null || rla.Id == null) {
				continue;
			}
			ResidentialLoanApplication anterior = solicitudesAnteriores.get(rla.Id);
			if (anterior == null || anterior.FSC_Subestado__c == SUBESTADO_ANALISIS_CREDITO) {
				continue;
			}

			Boolean cambiaAAnalisis =
				rla.FSC_Subestado__c == SUBESTADO_ANALISIS_CREDITO &&
				anterior.FSC_Subestado__c != SUBESTADO_ANALISIS_CREDITO;

			Boolean activaDocCompletaEnRecepcion =
				rla.FSC_Doc_Completa_Analisis__c == true &&
				anterior.FSC_Doc_Completa_Analisis__c != true &&
				(rla.FSC_Subestado__c == SUBESTADO_RECEPCION_ANALISIS || anterior.FSC_Subestado__c == SUBESTADO_RECEPCION_ANALISIS);

			if (cambiaAAnalisis || activaDocCompletaEnRecepcion) {
				aValidar.add(rla);
				idsAValidar.add(rla.Id);
			}
		}

		if (idsAValidar.isEmpty()) {
			return;
		}

		Set<Id> conGarantia = obtenerSolicitudesConGarantiaValida(idsAValidar);
		for (ResidentialLoanApplication rla : aValidar) {
			if (!conGarantia.contains(rla.Id)) {
				rla.addError(MENSAJE_GARANTIA_REQUERIDA);
			}
		}
	}

	private static Set<Id> obtenerSolicitudesConGarantiaValida(Set<Id> solicitudIds) {
		Set<Id> conGarantia = new Set<Id>();
		if (solicitudIds == null || solicitudIds.isEmpty()) {
			return conGarantia;
		}

		for (FSC_Garantia__c garantia : [
			SELECT FSC_Residential_Loan_Application__c, FSC_Clase_de_Garantia__c
			FROM FSC_Garantia__c
			WHERE FSC_Residential_Loan_Application__c IN :solicitudIds
			WITH SYSTEM_MODE
		]) {
			if (garantia.FSC_Residential_Loan_Application__c != null && !String.isBlank(garantia.FSC_Clase_de_Garantia__c)) {
				conGarantia.add(garantia.FSC_Residential_Loan_Application__c);
			}
		}

		return conGarantia;
	}
}
