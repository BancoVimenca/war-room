global with sharing class FSC_MontosConsumoService implements Callable {
	public static final Id CONSUMO_RECORD_TYPE_ID = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
		.get('FSC_Solicitud_Credito_Consumo')
		.getRecordTypeId();

	private static final String RT_PRESTAMO = 'LoanAccount';
	private static final Set<String> RT_TARJETAS = new Set<String>{ 'CreditCard', 'Tarjetas_de_credito' };
	private static final String ESTADO_VIGENTE = 'VIGENTE';

	private static final Set<String> SUBESTADOS_EDITABLES = new Set<String>{
		null,
		'',
		'Completando información',
		'En validación PEP/Listas',
		'En Motor Buró',
		'Recepción de documentos – Análisis'
	};

	private static final Set<String> ESTADOS_CERRADOS_RLA = new Set<String>{
		'Cerrada Ganada',
		'Cerrada Perdida'
	};

	public class ProductoRefinanciamientoDTO {
		@AuraEnabled public Id id;
		@AuraEnabled public String entidad;
		@AuraEnabled public String numeroCuenta;
		@AuraEnabled public String producto;
		@AuraEnabled public String lineaProducto;
		@AuraEnabled public String estado;
		@AuraEnabled public String moneda;
		@AuraEnabled public Decimal balance;
		@AuraEnabled public Boolean esPrestamo;
		@AuraEnabled public Boolean esTarjeta;
		@AuraEnabled public Boolean esExterna;
	}

	public class ContextoRefinanciamientoDTO {
		@AuraEnabled public Id solicitudId;
		@AuraEnabled public Id cuentaId;
		@AuraEnabled public Boolean esConsumo;
		@AuraEnabled public Boolean puedeEditar;
		@AuraEnabled public String motivoSoloLectura;
		@AuraEnabled public String subestado;
		@AuraEnabled public String status;
		@AuraEnabled public Boolean esConsolidacion;
		@AuraEnabled public Boolean esRefinanciamiento;
		@AuraEnabled public Decimal deudaConsolidadaBV;
		@AuraEnabled public Decimal montoSolicitado;
		@AuraEnabled public Decimal montoARefinanciar;
		@AuraEnabled public Decimal montoAConsolidar;
		@AuraEnabled public Decimal montoComite;
		@AuraEnabled public Boolean seleccionPersistida;
		@AuraEnabled public Boolean seleccionConsolidacionPersistida;
		@AuraEnabled public List<Id> productosSeleccionadosIds;
		@AuraEnabled public List<Id> productosConsolidarIds;
		@AuraEnabled public List<ProductoRefinanciamientoDTO> productos;
		@AuraEnabled public List<ProductoRefinanciamientoDTO> productosRefinanciamiento;
		@AuraEnabled public List<ProductoRefinanciamientoDTO> productosConsolidacion;
	}

	// Devuelve todos los préstamos y tarjetas vigentes en Banco Vimenca (el LWC del OmniScript
	// filtra LoanAccount para Refinanciamiento y usa todos + facilidades externas para Consolidación).
	@AuraEnabled(cacheable=true)
	public static List<FinServ__FinancialAccount__c> obtenerProductos(Id cuentaId) {
		return consultarProductos(cuentaId, null, false, AccessLevel.USER_MODE);
	}

	private static List<FinServ__FinancialAccount__c> consultarProductos(
		Id cuentaId,
		Set<Id> seleccion,
		Boolean soloPrestamos,
		AccessLevel accessLevel
	) {
		if (cuentaId == null) {
			return new List<FinServ__FinancialAccount__c>();
		}
		String consulta = 'SELECT Id, Name, FinServ__FinancialAccountNumber__c, FIN_Linea_de_producto__c, ' +
			'FIN_Producto__r.Name, FIN_Moneda__c, FinServ__Status__c, FinServ__Balance__c, RecordType.DeveloperName ' +
			'FROM FinServ__FinancialAccount__c WHERE FinServ__PrimaryOwner__c = :cuentaId ' +
			'AND FinServ__Status__c = :estadoVigente AND FinServ__Balance__c > 0 ';
		Map<String, Object> filtros = new Map<String, Object>{
			'cuentaId' => cuentaId,
			'estadoVigente' => ESTADO_VIGENTE,
			'rtPrestamo' => RT_PRESTAMO
		};
		if (soloPrestamos == true) {
			consulta += 'AND RecordType.DeveloperName = :rtPrestamo';
		} else {
			consulta += 'AND (RecordType.DeveloperName = :rtPrestamo OR RecordType.DeveloperName IN :rtTarjetas)';
			filtros.put('rtTarjetas', RT_TARJETAS);
		}
		if (seleccion != null) {
			consulta += ' AND Id IN :seleccion';
			filtros.put('seleccion', seleccion);
		}
		return Database.queryWithBinds(consulta + ' ORDER BY RecordType.DeveloperName, FIN_Linea_de_producto__c, Id', filtros, accessLevel);
	}

	@AuraEnabled
	public static ContextoRefinanciamientoDTO obtenerContextoRefinanciamiento(Id solicitudId) {
		if (solicitudId == null || solicitudId.getSObjectType() != ResidentialLoanApplication.SObjectType) {
			throw crearAuraException('La solicitud de crédito no es válida.');
		}
		List<UserRecordAccess> accesos = [
			SELECT RecordId, HasReadAccess, HasEditAccess
			FROM UserRecordAccess
			WHERE UserId = :UserInfo.getUserId() AND RecordId = :solicitudId
		];
		if (accesos.isEmpty() || !accesos[0].HasReadAccess) {
			throw crearAuraException('No tiene acceso a esta solicitud.');
		}
		Boolean hasEditAccess = accesos[0].HasEditAccess == true;

		List<ResidentialLoanApplication> solicitudes = [
			SELECT Id, AccountId, RecordTypeId, Status, FSC_Subestado__c,
				FSC_CreditoAprobado__c, FSC_SolicitudAprobadaPorComite__c,
				FSC_EsConsolidacionDeudas__c, FSC_EsRefinanciamiento__c,
				FSC_DeudaConsolidadaBV__c, FSC_Monto__c, FSC_MontoARefinanciar__c,
				FSC_MontoAConsolidar__c, FSC_MontoComite__c, FSC_MontoFacilidadesInstituciones__c,
				FSC_ProductosRefinanciarIds__c, FSC_ProductosConsolidarIds__c
			FROM ResidentialLoanApplication
			WHERE Id = :solicitudId
			WITH SYSTEM_MODE
		];
		if (solicitudes.isEmpty()) {
			throw crearAuraException('La solicitud de crédito no existe.');
		}

		ResidentialLoanApplication solicitud = solicitudes[0];
		ContextoRefinanciamientoDTO dto = new ContextoRefinanciamientoDTO();
		dto.solicitudId = solicitud.Id;
		dto.cuentaId = solicitud.AccountId;
		dto.esConsumo = solicitud.RecordTypeId == CONSUMO_RECORD_TYPE_ID;
		dto.subestado = solicitud.FSC_Subestado__c;
		dto.status = solicitud.Status;
		dto.esConsolidacion = solicitud.FSC_EsConsolidacionDeudas__c == true;
		dto.esRefinanciamiento = solicitud.FSC_EsRefinanciamiento__c == true;
		dto.deudaConsolidadaBV = solicitud.FSC_DeudaConsolidadaBV__c ?? 0;
		dto.montoSolicitado = solicitud.FSC_Monto__c ?? 0;
		dto.montoARefinanciar = solicitud.FSC_MontoARefinanciar__c ?? 0;
		dto.montoAConsolidar = solicitud.FSC_MontoAConsolidar__c ?? 0;
		dto.montoComite = calcularMontoComite(
			dto.esConsolidacion,
			dto.esRefinanciamiento,
			dto.deudaConsolidadaBV,
			dto.montoARefinanciar,
			dto.montoSolicitado
		);
		dto.seleccionPersistida = String.isNotBlank(solicitud.FSC_ProductosRefinanciarIds__c);
		dto.seleccionConsolidacionPersistida = String.isNotBlank(solicitud.FSC_ProductosConsolidarIds__c);
		dto.productosSeleccionadosIds = new List<Id>();
		dto.productosConsolidarIds = new List<Id>();
		dto.productosRefinanciamiento = new List<ProductoRefinanciamientoDTO>();
		dto.productosConsolidacion = new List<ProductoRefinanciamientoDTO>();
		dto.productos = dto.productosRefinanciamiento;

		if (!dto.esConsumo) {
			dto.puedeEditar = false;
			dto.motivoSoloLectura = 'Solo aplica a solicitudes de crédito de Consumo.';
			return dto;
		}

		String motivoBloqueo = evaluarMotivoSoloLectura(solicitud, hasEditAccess);
		dto.puedeEditar = motivoBloqueo == null;
		dto.motivoSoloLectura = motivoBloqueo;

		Set<Id> idsRefDisponibles = new Set<Id>();
		Set<Id> idsConsDisponibles = new Set<Id>();
		for (FinServ__FinancialAccount__c cuenta : consultarProductos(solicitud.AccountId, null, false, AccessLevel.SYSTEM_MODE)) {
			ProductoRefinanciamientoDTO item = mapearProductoBV(cuenta);
			if (item.esPrestamo) {
				dto.productosRefinanciamiento.add(item);
				idsRefDisponibles.add(item.id);
			}
			dto.productosConsolidacion.add(item);
			idsConsDisponibles.add(item.id);
		}

		for (FSC_Facilidad_Otra_Institucion__c externa : consultarFacilidadesExternas(solicitudId, null)) {
			ProductoRefinanciamientoDTO item = mapearFacilidadExterna(externa);
			dto.productosConsolidacion.add(item);
			idsConsDisponibles.add(item.id);
		}

		List<Id> idsRefGuardados = parsearIdsSeleccionados(solicitud.FSC_ProductosRefinanciarIds__c);
		List<Id> idsConsGuardados = parsearIdsConsolidacion(solicitud.FSC_ProductosConsolidarIds__c);

		// Preservar en lectura abierta los productos BV previamente seleccionados aunque hayan cambiado de estado o balance.
		Set<Id> idsHistoricosFaltantes = new Set<Id>();
		Set<Id> idsRefHistoricos = new Set<Id>();
		Set<Id> idsConsHistoricos = new Set<Id>();
		for (Id idGuardado : idsRefGuardados) {
			if (!idsRefDisponibles.contains(idGuardado)) {
				idsHistoricosFaltantes.add(idGuardado);
				idsRefHistoricos.add(idGuardado);
			}
		}
		for (Id idConsGuardado : idsConsGuardados) {
			if (!idsConsDisponibles.contains(idConsGuardado) && idConsGuardado.getSObjectType() == FinServ__FinancialAccount__c.SObjectType) {
				idsHistoricosFaltantes.add(idConsGuardado);
				idsConsHistoricos.add(idConsGuardado);
			}
		}
		if (!idsHistoricosFaltantes.isEmpty() && solicitud.AccountId != null) {
			for (FinServ__FinancialAccount__c cuentaHist : [
				SELECT Id, Name, FinServ__FinancialAccountNumber__c, FIN_Linea_de_producto__c,
					FIN_Producto__r.Name, FIN_Moneda__c, FinServ__Status__c, FinServ__Balance__c, RecordType.DeveloperName
				FROM FinServ__FinancialAccount__c
				WHERE FinServ__PrimaryOwner__c = :solicitud.AccountId AND Id IN :idsHistoricosFaltantes
				WITH SYSTEM_MODE
				ORDER BY RecordType.DeveloperName, FIN_Linea_de_producto__c, Id
			]) {
				ProductoRefinanciamientoDTO itemHist = mapearProductoBV(cuentaHist);
				if (itemHist.esPrestamo && idsRefHistoricos.contains(cuentaHist.Id) && !idsRefDisponibles.contains(cuentaHist.Id)) {
					dto.productosRefinanciamiento.add(itemHist);
					idsRefDisponibles.add(cuentaHist.Id);
				}
				if (idsConsHistoricos.contains(cuentaHist.Id) && !idsConsDisponibles.contains(cuentaHist.Id)) {
					dto.productosConsolidacion.add(itemHist);
					idsConsDisponibles.add(cuentaHist.Id);
				}
			}
		}

		for (Id idGuardado : idsRefGuardados) {
			if (idsRefDisponibles.contains(idGuardado)) {
				dto.productosSeleccionadosIds.add(idGuardado);
			}
		}

		for (Id idConsGuardado : idsConsGuardados) {
			if (idsConsDisponibles.contains(idConsGuardado)) {
				dto.productosConsolidarIds.add(idConsGuardado);
			}
		}

		return dto;
	}

	@AuraEnabled
	public static ContextoRefinanciamientoDTO actualizarRefinanciamiento(
		Id solicitudId,
		Boolean esConsolidacion,
		Boolean esRefinanciamiento,
		List<Id> productosRefinanciamientoIds,
		List<Id> productosConsolidacionIds
	) {
		if (solicitudId == null || solicitudId.getSObjectType() != ResidentialLoanApplication.SObjectType) {
			throw crearAuraException('La solicitud de crédito no es válida.');
		}
		List<UserRecordAccess> accesos = [
			SELECT RecordId, HasEditAccess
			FROM UserRecordAccess
			WHERE UserId = :UserInfo.getUserId() AND RecordId = :solicitudId
		];
		Boolean hasEditAccess = !accesos.isEmpty() && accesos[0].HasEditAccess == true;

		List<ResidentialLoanApplication> solicitudes = [
			SELECT Id, AccountId, RecordTypeId, Status, FSC_Subestado__c,
				FSC_CreditoAprobado__c, FSC_SolicitudAprobadaPorComite__c,
				FSC_EsConsolidacionDeudas__c, FSC_EsRefinanciamiento__c,
				FSC_DeudaConsolidadaBV__c, FSC_Monto__c, FSC_MontoARefinanciar__c,
				FSC_MontoAConsolidar__c, FSC_MontoComite__c, FSC_MontoFacilidadesInstituciones__c,
				FSC_ProductosRefinanciarIds__c, FSC_ProductosConsolidarIds__c
			FROM ResidentialLoanApplication
			WHERE Id = :solicitudId
			WITH SYSTEM_MODE
			FOR UPDATE
		];
		if (solicitudes.isEmpty() || solicitudes[0].RecordTypeId != CONSUMO_RECORD_TYPE_ID) {
			throw crearAuraException('La solicitud de consumo no es válida.');
		}

		ResidentialLoanApplication solicitud = solicitudes[0];
		String motivoBloqueo = evaluarMotivoSoloLectura(solicitud, hasEditAccess);
		if (motivoBloqueo != null) {
			throw crearAuraException(motivoBloqueo);
		}

		Boolean esCons = esConsolidacion == true;
		Boolean esRef = esRefinanciamiento == true;

		// 1. Refinanciamiento: SOLO préstamos vigentes en Banco Vimenca.
		Decimal montoRefinanciar = 0;
		List<Id> idsRefValidos = new List<Id>();
		if (esRef && productosRefinanciamientoIds != null && !productosRefinanciamientoIds.isEmpty()) {
			Set<Id> selRef = new Set<Id>(productosRefinanciamientoIds);
			for (FinServ__FinancialAccount__c prestamo : consultarProductos(solicitud.AccountId, selRef, true, AccessLevel.SYSTEM_MODE)) {
				idsRefValidos.add(prestamo.Id);
				montoRefinanciar += prestamo.FinServ__Balance__c ?? 0;
			}
		}
		String idsRefJson = esRef ? JSON.serialize(idsRefValidos) : null;

		// 2. Consolidación: Préstamos vigentes BV + Tarjetas vigentes BV + Facilidades Otras Instituciones.
		Decimal montoConsolidar = 0;
		List<Id> bvConsValidos = new List<Id>();
		List<Id> extConsValidos = new List<Id>();
		if (esCons && productosConsolidacionIds != null && !productosConsolidacionIds.isEmpty()) {
			Set<Id> selBv = new Set<Id>();
			Set<Id> selExt = new Set<Id>();
			for (Id itemId : productosConsolidacionIds) {
				if (itemId == null) {
					continue;
				}
				if (itemId.getSObjectType() == FinServ__FinancialAccount__c.SObjectType) {
					selBv.add(itemId);
				} else if (itemId.getSObjectType() == FSC_Facilidad_Otra_Institucion__c.SObjectType) {
					selExt.add(itemId);
				}
			}
			if (!selBv.isEmpty()) {
				for (FinServ__FinancialAccount__c cuenta : consultarProductos(solicitud.AccountId, selBv, false, AccessLevel.SYSTEM_MODE)) {
					bvConsValidos.add(cuenta.Id);
					montoConsolidar += cuenta.FinServ__Balance__c ?? 0;
				}
			}
			if (!selExt.isEmpty()) {
				for (FSC_Facilidad_Otra_Institucion__c externa : consultarFacilidadesExternas(solicitudId, selExt)) {
					extConsValidos.add(externa.Id);
					montoConsolidar += externa.FSC_Balance__c ?? 0;
				}
			}
		}
		String idsConsJson = esCons ? serializarIdsConsolidacion(bvConsValidos, extConsValidos) : null;

		Decimal montoExterno = calcularMontoExterno(solicitudId);
		Decimal montoComite = calcularMontoComite(
			esCons,
			esRef,
			solicitud.FSC_DeudaConsolidadaBV__c,
			montoRefinanciar,
			solicitud.FSC_Monto__c
		);

		ResidentialLoanApplication actualizacion = new ResidentialLoanApplication(
			Id = solicitudId,
			FSC_EsConsolidacionDeudas__c = esCons,
			FSC_EsRefinanciamiento__c = esRef,
			FSC_ProductosRefinanciarIds__c = idsRefJson,
			FSC_ProductosConsolidarIds__c = idsConsJson,
			FSC_MontoFacilidadesInstituciones__c = montoExterno,
			FSC_MontoARefinanciar__c = montoRefinanciar,
			FSC_MontoAConsolidar__c = montoConsolidar,
			FSC_MontoComite__c = montoComite
		);
		update as system actualizacion;

		return obtenerContextoRefinanciamiento(solicitudId);
	}

	global Object call(String action, Map<String, Object> args) {
		if (action != 'guardarMontos') {
			throw new MontosConsumoException('Acción de montos de consumo no soportada.');
		}
		Map<String, Object> input = (Map<String, Object>) args.get('input');
		Map<String, Object> output = (Map<String, Object>) args.get('output');
		guardarMontos((Id) input.get('solicitudId'), (String) input.get('productosSeleccionados'));
		output.put('success', true);
		return true;
	}

	private static void guardarMontos(Id solicitudId, String productosSeleccionados) {
		if (solicitudId == null || solicitudId.getSObjectType() != ResidentialLoanApplication.SObjectType) {
			throw new MontosConsumoException('La solicitud de consumo no es válida.');
		}
		List<UserRecordAccess> accesos = [
			SELECT RecordId, HasEditAccess
			FROM UserRecordAccess
			WHERE UserId = :UserInfo.getUserId() AND RecordId = :solicitudId
		];
		if (accesos.isEmpty() || !accesos[0].HasEditAccess || !ResidentialLoanApplication.SObjectType.getDescribe().isUpdateable()) {
			throw new MontosConsumoException('No se pueden guardar los montos de esta solicitud de consumo.');
		}
		List<ResidentialLoanApplication> solicitudes = [
			SELECT Id, AccountId, FSC_EsConsolidacionDeudas__c, FSC_EsRefinanciamiento__c, FSC_DeudaConsolidadaBV__c, FSC_Monto__c,
				FSC_MontoFacilidadesInstituciones__c, FSC_MontoARefinanciar__c, FSC_MontoAConsolidar__c, FSC_MontoComite__c,
				FSC_ProductosRefinanciarIds__c, FSC_ProductosConsolidarIds__c
			FROM ResidentialLoanApplication
			WHERE Id = :solicitudId AND RecordTypeId = :CONSUMO_RECORD_TYPE_ID
			FOR UPDATE
		];
		if (solicitudes.isEmpty()) {
			throw new MontosConsumoException('La solicitud de consumo no es válida.');
		}

		ResidentialLoanApplication solicitud = solicitudes[0];
		Set<Id> selRefIds = new Set<Id>();
		Set<Id> selConsBvIds = new Set<Id>();
		List<Map<String, Object>> selConsExternas = new List<Map<String, Object>>();

		if (String.isNotBlank(productosSeleccionados)) {
			String trimmed = productosSeleccionados.trim();
			if (trimmed.startsWith('[')) {
				for (Id itemId : (List<Id>) JSON.deserialize(trimmed, List<Id>.class)) {
					if (itemId != null) {
						selRefIds.add(itemId);
					}
				}
			} else if (trimmed.startsWith('{')) {
				Map<String, Object> payload = (Map<String, Object>) JSON.deserializeUntyped(trimmed);
				selRefIds.addAll(extraerIdsDesdeLista(payload.get('refinanciamientoIds')));
				selConsBvIds.addAll(extraerIdsDesdeLista(payload.get('consolidacionBvIds')));
				if (payload.get('consolidacionExternas') instanceof List<Object>) {
					for (Object item : (List<Object>) payload.get('consolidacionExternas')) {
						if (item instanceof Map<String, Object>) {
							selConsExternas.add((Map<String, Object>) item);
						}
					}
				}
			}
		}

		// 1. Refinanciamiento: SOLO préstamos vigentes BV.
		Decimal montoRefinanciar = 0;
		List<Id> idsRefValidos = new List<Id>();
		if (solicitud.FSC_EsRefinanciamiento__c == true && !selRefIds.isEmpty()) {
			for (FinServ__FinancialAccount__c prestamo : consultarProductos(solicitud.AccountId, selRefIds, true, AccessLevel.SYSTEM_MODE)) {
				idsRefValidos.add(prestamo.Id);
				montoRefinanciar += prestamo.FinServ__Balance__c ?? 0;
			}
		}
		String idsRefJson = solicitud.FSC_EsRefinanciamiento__c == true ? JSON.serialize(idsRefValidos) : null;

		// 2. Consolidación: Préstamos + TC vigentes BV + Facilidades Otras Instituciones.
		Decimal montoConsolidar = 0;
		List<Id> bvConsValidos = new List<Id>();
		List<Id> extConsValidos = new List<Id>();
		if (solicitud.FSC_EsConsolidacionDeudas__c == true) {
			if (!selConsBvIds.isEmpty()) {
				for (FinServ__FinancialAccount__c cuenta : consultarProductos(solicitud.AccountId, selConsBvIds, false, AccessLevel.SYSTEM_MODE)) {
					bvConsValidos.add(cuenta.Id);
					montoConsolidar += cuenta.FinServ__Balance__c ?? 0;
				}
			}
			if (!selConsExternas.isEmpty()) {
				List<FSC_Facilidad_Otra_Institucion__c> externasDb = consultarFacilidadesExternas(solicitudId, null);
				Set<Id> usadas = new Set<Id>();
				for (Map<String, Object> extItem : selConsExternas) {
					FSC_Facilidad_Otra_Institucion__c match = encontrarFacilidadExterna(extItem, externasDb, usadas);
					if (match != null) {
						usadas.add(match.Id);
						extConsValidos.add(match.Id);
						montoConsolidar += match.FSC_Balance__c ?? 0;
					}
				}
			}
		}
		String idsConsJson = solicitud.FSC_EsConsolidacionDeudas__c == true
			? serializarIdsConsolidacion(bvConsValidos, extConsValidos)
			: null;

		Decimal montoExterno = calcularMontoExterno(solicitudId);
		ResidentialLoanApplication montos = new ResidentialLoanApplication(
			Id = solicitudId,
			FSC_ProductosRefinanciarIds__c = idsRefJson,
			FSC_ProductosConsolidarIds__c = idsConsJson,
			FSC_MontoFacilidadesInstituciones__c = montoExterno,
			FSC_MontoARefinanciar__c = montoRefinanciar,
			FSC_MontoAConsolidar__c = montoConsolidar,
			FSC_MontoComite__c = calcularMontoComite(
				solicitud.FSC_EsConsolidacionDeudas__c,
				solicitud.FSC_EsRefinanciamiento__c,
				solicitud.FSC_DeudaConsolidadaBV__c,
				montoRefinanciar,
				solicitud.FSC_Monto__c
			)
		);
		if (solicitud.FSC_MontoFacilidadesInstituciones__c != montos.FSC_MontoFacilidadesInstituciones__c ||
			solicitud.FSC_MontoARefinanciar__c != montos.FSC_MontoARefinanciar__c ||
			solicitud.FSC_MontoAConsolidar__c != montos.FSC_MontoAConsolidar__c ||
			solicitud.FSC_MontoComite__c != montos.FSC_MontoComite__c ||
			solicitud.FSC_ProductosRefinanciarIds__c != montos.FSC_ProductosRefinanciarIds__c ||
			solicitud.FSC_ProductosConsolidarIds__c != montos.FSC_ProductosConsolidarIds__c) {
			update as system montos;
		}
	}

	// Exposición neta: Monto del crédito + Deuda Actual Total en BV descontando lo refinanciado cuando aplica Refinanciamiento.
	public static Decimal calcularMontoComite(
		Boolean esConsolidacion,
		Boolean esRefinanciamiento,
		Decimal deudaBV,
		Decimal refinanciamiento,
		Decimal montoSolicitado
	) {
		Decimal base = montoSolicitado ?? 0;
		Decimal deudaActualBV = deudaBV ?? 0;
		if (esRefinanciamiento == true) {
			Decimal deudaNoRefinanciada = Math.max(0, deudaActualBV - (refinanciamiento ?? 0));
			return base + deudaNoRefinanciada;
		}
		return base + deudaActualBV;
	}

	public static Decimal calcularMontoComite(Decimal deudaBV, Decimal refinanciamiento, Decimal montoSolicitado) {
		return calcularMontoComite(false, false, deudaBV, refinanciamiento, montoSolicitado);
	}

	private static List<FSC_Facilidad_Otra_Institucion__c> consultarFacilidadesExternas(Id solicitudId, Set<Id> seleccion) {
		if (solicitudId == null) {
			return new List<FSC_Facilidad_Otra_Institucion__c>();
		}
		if (seleccion != null) {
			return [
				SELECT Id, Name, FSC_EntidadFinanciera__c, FSC_TipoFacilidad__c, FSC_Facilidad__c,
					FSC_DescripcionFacilidad__c, FSC_Moneda__c, FSC_Balance__c
				FROM FSC_Facilidad_Otra_Institucion__c
				WHERE FSC_LoanApplicant__c IN (
					SELECT Id FROM LoanApplicant
					WHERE LoanApplicationId = :solicitudId AND FSC_TipoSolicitante__c = 'Deudor'
				)
				AND Id IN :seleccion
				WITH SYSTEM_MODE
				ORDER BY CreatedDate, Id
			];
		}
		return [
			SELECT Id, Name, FSC_EntidadFinanciera__c, FSC_TipoFacilidad__c, FSC_Facilidad__c,
				FSC_DescripcionFacilidad__c, FSC_Moneda__c, FSC_Balance__c
			FROM FSC_Facilidad_Otra_Institucion__c
			WHERE FSC_LoanApplicant__c IN (
				SELECT Id FROM LoanApplicant
				WHERE LoanApplicationId = :solicitudId AND FSC_TipoSolicitante__c = 'Deudor'
			)
			WITH SYSTEM_MODE
			ORDER BY CreatedDate, Id
		];
	}

	private static FSC_Facilidad_Otra_Institucion__c encontrarFacilidadExterna(
		Map<String, Object> extItem,
		List<FSC_Facilidad_Otra_Institucion__c> externasDb,
		Set<Id> usadas
	) {
		String rawId = extItem.get('id') == null ? null : String.valueOf(extItem.get('id')).trim();
		if (String.isNotBlank(rawId)) {
			for (FSC_Facilidad_Otra_Institucion__c db : externasDb) {
				if (!usadas.contains(db.Id) && String.valueOf(db.Id) == rawId) {
					return db;
				}
			}
		}
		String claveBuscada = claveFacilidadExterna(
			(String) extItem.get('entidad'),
			(String) extItem.get('tipoFacilidad'),
			(String) extItem.get('facilidad'),
			extItem.get('balance')
		);
		for (FSC_Facilidad_Otra_Institucion__c db : externasDb) {
			if (usadas.contains(db.Id)) {
				continue;
			}
			String claveDb = claveFacilidadExterna(
				db.FSC_EntidadFinanciera__c,
				db.FSC_TipoFacilidad__c,
				db.FSC_Facilidad__c,
				db.FSC_Balance__c
			);
			if (claveDb == claveBuscada) {
				return db;
			}
		}
		return null;
	}

	private static String claveFacilidadExterna(String entidad, String tipo, String facilidad, Object balance) {
		Decimal bal = 0;
		if (balance != null && String.isNotBlank(String.valueOf(balance))) {
			try {
				bal = Decimal.valueOf(String.valueOf(balance)).setScale(2);
			} catch (Exception ex) {
				bal = 0;
			}
		}
		return normalizarClave(entidad) + '|' + normalizarClave(tipo) + '|' + normalizarClave(facilidad) + '|' + String.valueOf(bal);
	}

	private static String normalizarClave(String valor) {
		return String.isBlank(valor) ? '' : valor.trim().toLowerCase();
	}

	private static ProductoRefinanciamientoDTO mapearProductoBV(FinServ__FinancialAccount__c cuenta) {
		String rt = cuenta.RecordType == null ? '' : cuenta.RecordType.DeveloperName;
		ProductoRefinanciamientoDTO item = new ProductoRefinanciamientoDTO();
		item.id = cuenta.Id;
		item.entidad = 'Banco Vimenca';
		item.numeroCuenta = String.isNotBlank(cuenta.FinServ__FinancialAccountNumber__c)
			? cuenta.FinServ__FinancialAccountNumber__c
			: cuenta.Name;
		item.producto = (cuenta.FIN_Producto__r != null && String.isNotBlank(cuenta.FIN_Producto__r.Name))
			? cuenta.FIN_Producto__r.Name
			: cuenta.FIN_Linea_de_producto__c;
		item.lineaProducto = cuenta.FIN_Linea_de_producto__c;
		item.estado = cuenta.FinServ__Status__c;
		item.moneda = String.isNotBlank(cuenta.FIN_Moneda__c) ? cuenta.FIN_Moneda__c : 'DOP';
		item.balance = cuenta.FinServ__Balance__c ?? 0;
		item.esPrestamo = rt == RT_PRESTAMO;
		item.esTarjeta = RT_TARJETAS.contains(rt);
		item.esExterna = false;
		return item;
	}

	private static ProductoRefinanciamientoDTO mapearFacilidadExterna(FSC_Facilidad_Otra_Institucion__c externa) {
		ProductoRefinanciamientoDTO item = new ProductoRefinanciamientoDTO();
		item.id = externa.Id;
		item.entidad = String.isNotBlank(externa.FSC_EntidadFinanciera__c) ? externa.FSC_EntidadFinanciera__c : 'Otra institución';
		item.numeroCuenta = externa.Name;
		item.producto = String.isNotBlank(externa.FSC_Facilidad__c) ? externa.FSC_Facilidad__c : externa.FSC_TipoFacilidad__c;
		item.lineaProducto = externa.FSC_TipoFacilidad__c;
		item.estado = 'Otra institución';
		item.moneda = String.isNotBlank(externa.FSC_Moneda__c) ? externa.FSC_Moneda__c : 'DOP';
		item.balance = externa.FSC_Balance__c ?? 0;
		item.esPrestamo = false;
		item.esTarjeta = false;
		item.esExterna = true;
		return item;
	}

	private static Decimal calcularMontoExterno(Id solicitudId) {
		AggregateResult[] facilidades = [
			SELECT SUM(FSC_Balance__c) total
			FROM FSC_Facilidad_Otra_Institucion__c
			WHERE FSC_LoanApplicant__c IN (
				SELECT Id FROM LoanApplicant
				WHERE LoanApplicationId = :solicitudId AND FSC_TipoSolicitante__c = 'Deudor'
			)
			WITH SYSTEM_MODE
		];
		return (Decimal) facilidades[0].get('total') ?? 0;
	}

	private static String evaluarMotivoSoloLectura(ResidentialLoanApplication solicitud, Boolean hasEditAccess) {
		if (ESTADOS_CERRADOS_RLA.contains(solicitud.Status)) {
			return 'Solo lectura: la solicitud se encuentra cerrada.';
		}
		if (solicitud.FSC_CreditoAprobado__c == true || solicitud.FSC_SolicitudAprobadaPorComite__c == true) {
			return 'Solo lectura: la solicitud ya fue aprobada.';
		}
		if (!SUBESTADOS_EDITABLES.contains(solicitud.FSC_Subestado__c)) {
			return 'Solo lectura: solo se puede modificar antes de pasar a Análisis de crédito.';
		}
		if (!hasEditAccess || !ResidentialLoanApplication.SObjectType.getDescribe().isUpdateable()) {
			return 'Solo lectura: no cuenta con permisos de edición sobre esta solicitud.';
		}
		return null;
	}

	private static String serializarIdsConsolidacion(List<Id> bvIds, List<Id> externasIds) {
		return JSON.serialize(new Map<String, List<Id>>{
			'bvIds' => bvIds,
			'externasIds' => externasIds
		});
	}

	private static List<Id> parsearIdsSeleccionados(String idsJson) {
		if (String.isBlank(idsJson) || !idsJson.trim().startsWith('[')) {
			return new List<Id>();
		}
		try {
			return (List<Id>) JSON.deserialize(idsJson, List<Id>.class);
		} catch (Exception ex) {
			return new List<Id>();
		}
	}

	private static List<Id> parsearIdsConsolidacion(String idsJson) {
		List<Id> resultado = new List<Id>();
		if (String.isBlank(idsJson)) {
			return resultado;
		}
		String trimmed = idsJson.trim();
		try {
			if (trimmed.startsWith('[')) {
				return (List<Id>) JSON.deserialize(trimmed, List<Id>.class);
			}
			if (trimmed.startsWith('{')) {
				Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(trimmed);
				resultado.addAll(extraerIdsDesdeLista(parsed.get('bvIds')));
				resultado.addAll(extraerIdsDesdeLista(parsed.get('externasIds')));
			}
		} catch (Exception ex) {
			return new List<Id>();
		}
		return resultado;
	}

	private static List<Id> extraerIdsDesdeLista(Object rawList) {
		List<Id> ids = new List<Id>();
		if (!(rawList instanceof List<Object>)) {
			return ids;
		}
		for (Object raw : (List<Object>) rawList) {
			if (raw == null) {
				continue;
			}
			try {
				ids.add(Id.valueOf(String.valueOf(raw).trim()));
			} catch (Exception ex) {
				// Ignorar identificadores inválidos.
			}
		}
		return ids;
	}

	private static AuraHandledException crearAuraException(String mensaje) {
		AuraHandledException ex = new AuraHandledException(mensaje);
		ex.setMessage(mensaje);
		return ex;
	}

	public class MontosConsumoException extends Exception {
	}
}
