global with sharing class FSC_MontosConsumoService implements Callable {
	public static final Id CONSUMO_RECORD_TYPE_ID = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
		.get('FSC_Solicitud_Credito_Consumo')
		.getRecordTypeId();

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
		@AuraEnabled public String numeroCuenta;
		@AuraEnabled public String producto;
		@AuraEnabled public String lineaProducto;
		@AuraEnabled public String estado;
		@AuraEnabled public Decimal balance;
		@AuraEnabled public Boolean esTarjeta;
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
		@AuraEnabled public Decimal montoComite;
		@AuraEnabled public Boolean seleccionPersistida;
		@AuraEnabled public List<Id> productosSeleccionadosIds;
		@AuraEnabled public List<ProductoRefinanciamientoDTO> productos;
	}

	@AuraEnabled(cacheable=true)
	public static List<FinServ__FinancialAccount__c> obtenerProductos(Id cuentaId) {
		return consultarProductos(cuentaId, null, AccessLevel.USER_MODE);
	}

	private static List<FinServ__FinancialAccount__c> consultarProductos(Id cuentaId, Set<Id> seleccion) {
		return consultarProductos(cuentaId, seleccion, AccessLevel.USER_MODE);
	}

	private static List<FinServ__FinancialAccount__c> consultarProductos(Id cuentaId, Set<Id> seleccion, AccessLevel accessLevel) {
		if (cuentaId == null) {
			return new List<FinServ__FinancialAccount__c>();
		}
		String consulta = 'SELECT Id, Name, FinServ__FinancialAccountNumber__c, FIN_Linea_de_producto__c, ' +
			'FIN_Producto__r.Name, FinServ__Status__c, FinServ__Balance__c, RecordType.DeveloperName ' +
			'FROM FinServ__FinancialAccount__c WHERE FinServ__PrimaryOwner__c = :cuentaId ' +
			'AND (RecordType.DeveloperName = \'CreditCard\' ' +
			'OR (RecordType.DeveloperName = \'LoanAccount\' AND FIN_Producto__r.Name = \'CONSUMO\'))';
		Map<String, Object> filtros = new Map<String, Object>{ 'cuentaId' => cuentaId };
		if (seleccion != null) {
			consulta += ' AND Id IN :seleccion';
			filtros.put('seleccion', seleccion);
		}
		return Database.queryWithBinds(consulta + ' ORDER BY FIN_Linea_de_producto__c, Id', filtros, accessLevel);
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
				FSC_MontoComite__c, FSC_MontoFacilidadesInstituciones__c,
				FSC_ProductosRefinanciarIds__c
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
		dto.montoComite = solicitud.FSC_MontoComite__c ?? calcularMontoComite(
			dto.esConsolidacion,
			dto.esRefinanciamiento,
			dto.deudaConsolidadaBV,
			dto.montoARefinanciar,
			dto.montoSolicitado
		);
		dto.seleccionPersistida = String.isNotBlank(solicitud.FSC_ProductosRefinanciarIds__c);
		dto.productosSeleccionadosIds = new List<Id>();
		dto.productos = new List<ProductoRefinanciamientoDTO>();

		if (!dto.esConsumo) {
			dto.puedeEditar = false;
			dto.motivoSoloLectura = 'Solo aplica a solicitudes de crédito de Consumo.';
			return dto;
		}

		String motivoBloqueo = evaluarMotivoSoloLectura(solicitud, hasEditAccess);
		dto.puedeEditar = motivoBloqueo == null;
		dto.motivoSoloLectura = motivoBloqueo;

		List<FinServ__FinancialAccount__c> cuentas = consultarProductos(solicitud.AccountId, null, AccessLevel.SYSTEM_MODE);
		Set<Id> idsDisponibles = new Set<Id>();
		for (FinServ__FinancialAccount__c cuenta : cuentas) {
			idsDisponibles.add(cuenta.Id);
			ProductoRefinanciamientoDTO item = new ProductoRefinanciamientoDTO();
			item.id = cuenta.Id;
			item.numeroCuenta = String.isNotBlank(cuenta.FinServ__FinancialAccountNumber__c)
				? cuenta.FinServ__FinancialAccountNumber__c
				: cuenta.Name;
			item.producto = (cuenta.FIN_Producto__r != null && String.isNotBlank(cuenta.FIN_Producto__r.Name))
				? cuenta.FIN_Producto__r.Name
				: cuenta.FIN_Linea_de_producto__c;
			item.lineaProducto = cuenta.FIN_Linea_de_producto__c;
			item.estado = cuenta.FinServ__Status__c;
			item.balance = cuenta.FinServ__Balance__c ?? 0;
			item.esTarjeta = cuenta.RecordType != null && cuenta.RecordType.DeveloperName == 'CreditCard';
			dto.productos.add(item);
		}

		for (Id idGuardado : parsearIdsSeleccionados(solicitud.FSC_ProductosRefinanciarIds__c)) {
			if (idsDisponibles.contains(idGuardado)) {
				dto.productosSeleccionadosIds.add(idGuardado);
			}
		}

		return dto;
	}

	@AuraEnabled
	public static ContextoRefinanciamientoDTO actualizarRefinanciamiento(
		Id solicitudId,
		Boolean esConsolidacion,
		Boolean esRefinanciamiento,
		List<Id> productosIds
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
				FSC_MontoComite__c, FSC_MontoFacilidadesInstituciones__c,
				FSC_ProductosRefinanciarIds__c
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
		Decimal montoRefinanciar = 0;
		List<Id> idsValidos = new List<Id>();
		if (esRef && productosIds != null && !productosIds.isEmpty()) {
			Set<Id> seleccion = new Set<Id>(productosIds);
			for (FinServ__FinancialAccount__c producto : consultarProductos(solicitud.AccountId, seleccion, AccessLevel.SYSTEM_MODE)) {
				idsValidos.add(producto.Id);
				montoRefinanciar += producto.FinServ__Balance__c ?? 0;
			}
		}

		String idsJson = esRef ? JSON.serialize(idsValidos) : null;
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
			FSC_ProductosRefinanciarIds__c = idsJson,
			FSC_MontoFacilidadesInstituciones__c = montoExterno,
			FSC_MontoARefinanciar__c = montoRefinanciar,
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
				FSC_MontoFacilidadesInstituciones__c, FSC_MontoARefinanciar__c, FSC_MontoComite__c, FSC_ProductosRefinanciarIds__c
			FROM ResidentialLoanApplication
			WHERE Id = :solicitudId AND RecordTypeId = :CONSUMO_RECORD_TYPE_ID
			FOR UPDATE
		];
		if (solicitudes.isEmpty()) {
			throw new MontosConsumoException('La solicitud de consumo no es válida.');
		}

		ResidentialLoanApplication solicitud = solicitudes[0];
		Decimal montoRefinanciar = 0;
		List<Id> idsValidos = new List<Id>();
		if (solicitud.FSC_EsRefinanciamiento__c && String.isNotBlank(productosSeleccionados) && productosSeleccionados.startsWith('[')) {
			Set<Id> seleccion = new Set<Id>((List<Id>) JSON.deserialize(productosSeleccionados, List<Id>.class));
			for (FinServ__FinancialAccount__c producto : consultarProductos(solicitud.AccountId, seleccion)) {
				idsValidos.add(producto.Id);
				montoRefinanciar += producto.FinServ__Balance__c ?? 0;
			}
		}

		String idsJson = solicitud.FSC_EsRefinanciamiento__c ? JSON.serialize(idsValidos) : null;
		Decimal montoExterno = calcularMontoExterno(solicitudId);
		ResidentialLoanApplication montos = new ResidentialLoanApplication(
			Id = solicitudId,
			FSC_ProductosRefinanciarIds__c = idsJson,
			FSC_MontoFacilidadesInstituciones__c = montoExterno,
			FSC_MontoARefinanciar__c = montoRefinanciar,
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
			solicitud.FSC_MontoComite__c != montos.FSC_MontoComite__c ||
			solicitud.FSC_ProductosRefinanciarIds__c != montos.FSC_ProductosRefinanciarIds__c) {
			update as system montos;
		}
	}

	// Regla 2A: si Es Refinanciamiento = true (esté o no marcada Consolidación), prevalece la selección explícita.
	public static Decimal calcularMontoComite(
		Boolean esConsolidacion,
		Boolean esRefinanciamiento,
		Decimal deudaBV,
		Decimal refinanciamiento,
		Decimal montoSolicitado
	) {
		Decimal base = montoSolicitado ?? 0;
		if (esRefinanciamiento == true) {
			return (refinanciamiento ?? 0) + base;
		}
		if (esConsolidacion == true) {
			return (deudaBV ?? 0) + base;
		}
		return base;
	}

	public static Decimal calcularMontoComite(Decimal deudaBV, Decimal refinanciamiento, Decimal montoSolicitado) {
		return calcularMontoComite(false, false, deudaBV, refinanciamiento, montoSolicitado);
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

	private static AuraHandledException crearAuraException(String mensaje) {
		AuraHandledException ex = new AuraHandledException(mensaje);
		ex.setMessage(mensaje);
		return ex;
	}

	public class MontosConsumoException extends Exception {
	}
}
