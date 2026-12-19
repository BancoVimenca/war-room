public with sharing class FSC_GenerarPDFDesembolsoControlador {
	public List<FSC_RlaGarantiasTablaController.GarantiaRow> garantias { get; private set; }
	public String monedaSolicitud { get; private set; }
	public Boolean tieneGarantias { get { return !garantias.isEmpty(); } }
	public Boolean esPyme { get { return tieneGarantias && garantias[0].esPyme; } }
	public String FormulaCedula { get; private set; }
	public String FormulaFecha { get; private set; }
	public String FormulaMontoAprobado { get; private set; }
	public String FormulaNombreCliente { get; private set; }
	public String FormulaOficialActuante { get; private set; }
	public String FSCAyuntamientoRegistroCivil { get; private set; }
	public String FSCClasificacionSib { get; private set; }
	public String FSCCodigoAprobacion { get; private set; }
	public String FSCComisionAdminSeguroMonto { get; private set; }
	public String FSCComisionEndosoPoliza { get; private set; }
	public String FSCConfeccionCheque { get; private set; }
	public String FSCDesembolsoNeto { get; private set; }
	public String FSCFechaAprobacion { get; private set; }
	public String FSCFechaVencimiento { get; private set; }
	public String FSCFechaVencimientoContrato { get; private set; }
	public String FSCFormaDesembolso { get; private set; }
	public String FSCFormaPago { get; private set; }
	public String FSCGastosTramitacion { get; private set; }
	public String FSCHonorariosLegalizacion { get; private set; }
	public String FSCInscripcionHipoteca { get; private set; }
	public String FSCLineaCreditoNumero { get; private set; }
	public String FSCLineaFinanciera { get; private set; }
	public String FSCMontoCuotaRegular { get; private set; }
	public String FSCMontoDesembolsar { get; private set; }
	public String FSCMontoDesembolso { get; private set; }
	public String FSCMontoTotalCuotaMensual { get; private set; }
	public String FSCMora { get; private set; }
	public String FSCTasaFijaPor { get; private set; }
	public String FSCNumeroCliente { get; private set; }
	public String FSCObservaciones { get; private set; }
	public String FSCOtrosGastosLegales { get; private set; }
	public String FSCPlazoMeses { get; private set; }
	public String FSCProductoBanco { get; private set; }
	public String FSCSeguroPropiedadMonto { get; private set; }
	public String FSCNumeroPolizaSeguroVida { get; private set; }
	public String FSCSeguroVidaMonto { get; private set; }
	public String FSCSubAplicacion { get; private set; }
	public String FSCSucursal { get; private set; }
	public String FSCTasaInteres { get; private set; }
	public String FSCTasasServicios { get; private set; }
	public String FSCTipoCredito { get; private set; }
	public String FSCTipoDesembolsoSolicitado { get; private set; }
	public String FSCTipoGarantia { get; private set; }
	public String FSCTotalDescuentos { get; private set; }
	public String FSCTransferenciaInmobiliaria { get; private set; }

	public FSC_GenerarPDFDesembolsoControlador() {
		Map<String, String> p = ApexPages.currentPage().getParameters();
		// El generador ya envía el Id de la solicitud a esta página.
		String idParam = String.isBlank(p.get('Id')) ? p.get('id') : p.get('Id');
		Id solicitudId = String.isBlank(idParam) ? null : (Id) idParam;
		garantias = FSC_RlaGarantiasTablaController.getGarantias(solicitudId);
		monedaSolicitud = obtenerMonedaSolicitud(solicitudId);
		FormulaCedula = p.get('FormulaCedula');
		FormulaFecha = formatDateParam(p.get('FormulaFecha'));
		FormulaMontoAprobado = importeSinSimbolo(p.get('FormulaMontoAprobado'));
		FormulaNombreCliente = p.get('FormulaNombreCliente');
		FormulaOficialActuante = p.get('FormulaOficialActuante');
		FSCAyuntamientoRegistroCivil = importeSinSimbolo(p.get('FSC_AyuntamientoRegistroCivil__c'));
		FSCClasificacionSib = p.get('FSC_ClasificacionSib__c');
		FSCCodigoAprobacion = p.get('FSC_CodigoAprobacion__c');
		FSCComisionAdminSeguroMonto = importeSinSimbolo(p.get('FSC_ComisionAdminSeguroMonto__c'));
		FSCComisionEndosoPoliza = importeSinSimbolo(p.get('FSC_ComisionEndosoPoliza__c'));
		FSCConfeccionCheque = importeSinSimbolo(p.get('FSC_ConfeccionCheque__c'));
		FSCDesembolsoNeto = importeSinSimbolo(p.get('FSC_DesembolsoNeto__c'));
		FSCFechaAprobacion = formatDateParam(p.get('FSC_FechaAprobacion__c'));
		FSCFechaVencimiento = formatDateParam(p.get('FSC_FechaVencimiento__c'));
		FSCFechaVencimientoContrato = formatDateParam(p.get('FSC_FechaVencimientoContrato__c'));
		FSCFormaDesembolso = p.get('FSC_FormaDesembolso__c');
		FSCFormaPago = p.get('FSC_FormaPago__c');
		FSCGastosTramitacion = importeSinSimbolo(p.get('FSC_GastosTramitacion__c'));
		FSCHonorariosLegalizacion = importeSinSimbolo(p.get('FSC_HonorariosLegalizacion__c'));
		FSCInscripcionHipoteca = importeSinSimbolo(p.get('FSC_InscripcionHipoteca__c'));
		FSCLineaCreditoNumero = p.get('FSC_LineaCreditoNumero__c');
		FSCLineaFinanciera = p.get('FSC_LineaFinanciera__c');
		FSCMontoCuotaRegular = importeSinSimbolo(p.get('FSC_MontoCuotaRegular__c'));
		FSCMontoDesembolsar = importeSinSimbolo(p.get('FSC_MontoDesembolsar__c'));
		FSCMontoDesembolso = FSCMontoDesembolsar;
		FSCMontoTotalCuotaMensual = importeSinSimbolo(p.get('FSC_MontoTotalCuotaMensual__c'));
		FSCMora = p.get('FSC_Mora__c');
		FSCTasaFijaPor = p.get('FSC_TasaFijaPorMeses__c');
		FSCNumeroCliente = p.get('FSC_NumeroCliente__c');
		FSCObservaciones = p.get('FSC_Observaciones__c');
		FSCOtrosGastosLegales = importeSinSimbolo(p.get('FSC_OtrosGastosLegales__c'));
		FSCPlazoMeses = p.get('FSC_PlazoMeses__c');
		FSCProductoBanco = p.get('FSC_ProductoBanco__c');
		FSCSeguroPropiedadMonto = importeSinSimbolo(p.get('FSC_SeguroPropiedadMonto__c'));
		FSCNumeroPolizaSeguroVida = p.get('FSC_NumeroPolizaSeguroDeVida__c');
		FSCSeguroVidaMonto = importeSinSimbolo(p.get('FSC_SeguroVidaMonto__c'));
		FSCSubAplicacion = p.get('FSC_SubAplicacion__c');
		FSCSucursal = p.get('FSC_Sucursal__c');
		FSCTasaInteres = firstNonBlank(p.get('FSC_TasaInteres__c'), p.get('FSC_TasaInteresAprobada__c'));
		FSCTasasServicios = importeSinSimbolo(p.get('FSC_TasasServicios__c'));
		FSCTipoCredito = p.get('FSC_TipoCredito__c');
		FSCTipoDesembolsoSolicitado = p.get('FSC_TipoDesembolsoSolicitado__c');
		FSCTipoGarantia = firstNonBlank(p.get('FSC_TipoGarantia__c'), p.get('FSC_Tipo_de_Garantia__c'));
		FSCTotalDescuentos = importeSinSimbolo(p.get('FSC_TotalDescuentos__c'));
		FSCTransferenciaInmobiliaria = importeSinSimbolo(p.get('FSC_TransferenciaInmobiliaria__c'));
	}

	private static String firstNonBlank(String primaryValue, String fallbackValue) {
		return String.isNotBlank(primaryValue) ? primaryValue : fallbackValue;
	}

	private static String formatDateParam(String rawValue) {
		if (String.isBlank(rawValue)) {
			return null;
		}
		String trimmed = rawValue.trim();
		if (Pattern.matches('^\\d{2}-\\d{2}-\\d{4}(?:[\\sT].*)?$', trimmed)) {
			return trimmed.substring(0, 10);
		}
		if (Pattern.matches('^\\d{4}-\\d{2}-\\d{2}$', trimmed)) {
			List<String> parts = trimmed.split('-');
			return parts[2] + '-' + parts[1] + '-' + parts[0];
		}
		return ((Datetime) JSON.deserialize('"' + trimmed + '"', Datetime.class)).formatGMT('dd-MM-yyyy');
	}

	private static String obtenerMonedaSolicitud(Id solicitudId) {
		if (solicitudId == null || !Schema.SObjectType.ResidentialLoanApplication.fields.FSC_Moneda__c.isAccessible()) {
			return null;
		}
		List<ResidentialLoanApplication> solicitudes = [
			SELECT FSC_Moneda__c FROM ResidentialLoanApplication WHERE Id = :solicitudId WITH USER_MODE
		];
		String moneda = solicitudes.isEmpty() ? null : solicitudes[0].FSC_Moneda__c;
		return moneda == '3' ? 'EUR' : FSC_CreditCurrencyService.code(moneda);
	}

	private static String importeSinSimbolo(String valor) {
		if (String.isBlank(valor)) {
			return valor;
		}
		// Solo se formatea la planilla impresa. Los datos enviados para guardar conservan su valor.
		String moneda = '(?:RD\\$|US\\$|DOP|USD|EUR|€|\\$)';
		return valor.trim().replaceFirst('(?i)^([+-]?)\\s*' + moneda + '\\s*', '$1').replaceFirst('(?i)\\s*' + moneda + '$', '');
	}
}