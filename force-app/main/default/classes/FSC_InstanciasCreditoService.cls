public without sharing class FSC_InstanciasCreditoService {
	public static final String PROCESO = 'FSC_InstanciasAprobacionCredito';
	public static final String ANALISTA = 'Analista';
	public static final String ANALISTA_GERENCIA = 'Analista + Subgerente o Gerente';
	public static final String GERENCIA = 'Subgerente + Gerente';
	public static final String COMITE_I = 'Comité I';
	public static final String COMITE_II = 'Comité II';
	public static final String SUPERIOR = 'Comité Superior';
	public static final List<String> TODAS_INSTANCIAS = new List<String>{
		ANALISTA,
		ANALISTA_GERENCIA,
		GERENCIA,
		COMITE_I,
		COMITE_II,
		SUPERIOR
	};
	private static final Set<String> SUBETAPAS_PREVIAS_COMITE = new Set<String>{
		'Validación de Documentos',
		'Realizar Evaluación',
		'En Revisión Supervisor'
	};
	private static final Map<String, List<String>> GRUPOS_RESPALDO_ROL = new Map<String, List<String>>{
		'Subgerentes' => new List<String>{ 'FSC_AprobSubgerentes_Consumo', 'SUB_GERENTES_DE_CREDITO', 'FSC_GerentesAnalisisCredito' },
		'Gerentes' => new List<String>{ 'FSC_AprobGerentes_Consumo', 'GERENTES_DE_CR_DITO', 'FSC_GerentesAnalisisCredito' },
		'VPEjecutivo' => new List<String>{ 'FSC_ColaVPEjecutivo_PYME', 'FSC_PresidenciaOVPEjecutiva' },
		'VPBancaEmpresarial' => new List<String>{ 'FSC_ColaVPBancaEmpresarial_PYME', 'FSC_VPNegociosBancaEmpresarial' },
		'VPBancaPersonal' => new List<String>{ 'FSC_ColaVPBancaPersonal_PYME', 'FSC_VPNegociosBancaPersona' }
	};
	private static final Map<String, String> CAMPOS_ROL = new Map<String, String>{
		'Subgerentes' => 'FSC_UsuarioSubgerente__c',
		'Gerentes' => 'FSC_UsuarioGerente__c',
		'VPEjecutivo' => 'FSC_UsuarioVPEjecutivo__c',
		'VPBancaEmpresarial' => 'FSC_UsuarioVPBancaEmpresarial__c',
		'VPBancaPersonal' => 'FSC_UsuarioVPBancaPersonal__c'
	};
	public class Entrada {
		@InvocableVariable(required=true)
		public Id solicitudId;
	}
	public class Cotizacion {
		public Decimal monto;
		public Decimal tasa;
		public Date fecha;
	}

	@InvocableMethod(label='FSC - Iniciar instancias de aprobación de crédito')
	public static void iniciar(List<Entrada> entradas) {
		Set<Id> ids = new Set<Id>();
		for (Entrada entrada : entradas)
			if (entrada?.solicitudId != null)
				ids.add(entrada.solicitudId);
		Set<Id> pendientes = new Set<Id>();
		for (ProcessInstance proceso : [SELECT TargetObjectId FROM ProcessInstance WHERE TargetObjectId IN :ids AND Status = 'Pending']) {
			pendientes.add(proceso.TargetObjectId);
		}
		Map<String, Group> colas = consultarGruposElegibles();
		Map<Id, Set<Id>> miembros = miembrosActivos(colas.values());
		List<ResidentialLoanApplication> cambios = new List<ResidentialLoanApplication>();
		Map<Id, Set<Id>> responsables = new Map<Id, Set<Id>>();
		for (ResidentialLoanApplication solicitud : [
			SELECT
				Id,
				RecordType.DeveloperName,
				FSC_Monto__c,
				FSC_MontoComite__c,
				FSC_Moneda__c,
				FSC_UsuarioAnalista__c,
				FSC_Subestado__c,
				FSC_DebeRevisarSupervisor__c,
				FSC_InstanciaAprobacion__c,
				FSC_InstanciaAsignadaManual__c
			FROM ResidentialLoanApplication
			WHERE Id IN :ids
		]) {
			if (pendientes.contains(solicitud.Id))
				continue;
			String producto = solicitud.RecordType.DeveloperName.substringAfter('FSC_Solicitud_Credito_');
			if (!new Set<String>{ 'Consumo', 'Hipotecario', 'Vehiculo', 'PYME' }.contains(producto))
				continue;
			Cotizacion cotizacion = cotizar(solicitud.FSC_MontoComite__c ?? solicitud.FSC_Monto__c, solicitud.FSC_Moneda__c);
			Boolean conservarManual =
				solicitud.FSC_InstanciaAsignadaManual__c == true &&
				solicitud.FSC_Subestado__c == 'Análisis de crédito' &&
				String.isNotBlank(solicitud.FSC_InstanciaAprobacion__c);
			String instancia = conservarManual ? solicitud.FSC_InstanciaAprobacion__c : resolverInstancia(producto, cotizacion.monto);
			ResidentialLoanApplication cambio = new ResidentialLoanApplication(
				Id = solicitud.Id,
				FSC_Subestado__c = 'Análisis de crédito',
				FSC_SubetapaAnalisis__c = 'Validación de Documentos',
				FSC_InstanciaAprobacion__c = instancia,
				FSC_InstanciaAsignadaManual__c = conservarManual,
				FSC_CreditoAprobado__c = false,
				FSC_RevisionAnalistaCompleta__c = false,
				FSC_MontoInstanciaDOP__c = cotizacion.monto,
				FSC_TasaInstancia__c = cotizacion.tasa,
				FSC_FechaTasaInstancia__c = cotizacion.fecha,
				FSC_DebeRevisarComite__c = false,
				FSC_DebeRevisarSupervisor__c = false,
				FSC_Aprobado_con_Condiciones__c = false,
				FSC_UsuarioSubgerente__c = null,
				FSC_UsuarioGerente__c = null,
				FSC_UsuarioVPEjecutivo__c = null,
				FSC_UsuarioVPBancaEmpresarial__c = null,
				FSC_UsuarioVPBancaPersonal__c = null,
				FSC_UsuarioComite__c = null
			);
			cambio.FSC_MontoAprobado__c = null;
			cambio.FSC_PlazoMesesAprobado__c = null;
			cambio.FSC_TasaInteresAprobada__c = null;
			cambio.FSC_CuotaAprobada__c = null;
			if (solicitud.FSC_Subestado__c == 'Recepción de documentos – Análisis')
				cambio.FSC_DocumentacionValidadaAnalista__c = false;
			Set<Id> usuarios = new Set<Id>();
			String colaAnalista = 'FSC_ColaAnalistasDeCredito_' + producto;
			Set<Id> analistas = candidatos(colas, miembros, colaAnalista);
			cambio.FSC_UsuarioAnalista__c = analistas.contains(solicitud.FSC_UsuarioAnalista__c)
				? solicitud.FSC_UsuarioAnalista__c
				: elegir(analistas, colaAnalista, true);
			usuarios.add(cambio.FSC_UsuarioAnalista__c);
			asignarResponsablesInstancia(cambio, instancia, producto, colas, miembros, usuarios);
			responsables.put(solicitud.Id, usuarios);
			cambios.add(cambio);
		}
		if (cambios.isEmpty())
			return;
		update cambios;
		compartir(responsables);
		List<Approval.ProcessSubmitRequest> envios = new List<Approval.ProcessSubmitRequest>();
		for (ResidentialLoanApplication cambio : cambios) {
			Approval.ProcessSubmitRequest envio = new Approval.ProcessSubmitRequest();
			envio.setObjectId(cambio.Id);
			envio.setProcessDefinitionNameOrId(PROCESO);
			envio.setComments('Instancia: ' + cambio.FSC_InstanciaAprobacion__c + '. Aprobaciones en orden secuencial.');
			envios.add(envio);
		}
		for (Approval.ProcessResult resultado : Approval.process(envios)) {
			if (!resultado.isSuccess())
				throw new AuraHandledException('No se pudo iniciar la aprobación: ' + resultado.getErrors()[0].getMessage());
		}
	}

	public static String resolverInstancia(String producto, Decimal monto) {
		if (monto == null || monto <= 0)
			throw new AuraHandledException('El crédito debe tener un monto mayor a cero.');
		if (producto == 'PYME') {
			if (monto < 500000)
				return ANALISTA;
			if (monto <= 2500000)
				return COMITE_I;
		} else {
			if (monto <= 100000)
				return ANALISTA;
			if (monto <= 1000000)
				return ANALISTA_GERENCIA;
			if (monto <= 7000000)
				return GERENCIA;
		}
		return monto <= 40000000 ? COMITE_II : SUPERIOR;
	}

	public static Cotizacion cotizar(Decimal monto, String moneda) {
		Cotizacion resultado = new Cotizacion();
		resultado.tasa = 1;
		resultado.fecha = Date.today();
		if (moneda != '1' && moneda != 'DOP') {
			String codigo = moneda == '2' ? 'USD' : (moneda == '3' ? 'EUR' : moneda);
			FSC_TasaCambioCredito__mdt seleccionada;
			for (FSC_TasaCambioCredito__mdt tasa : FSC_TasaCambioCredito__mdt.getAll().values()) {
				if (
					tasa.FSC_MonedaOrigen__c == codigo &&
					tasa.FSC_MonedaDestino__c == 'DOP' &&
					tasa.FSC_TipoCotizacion__c == 'VENTA' &&
					tasa.FSC_Tasa__c > 0 &&
					tasa.FSC_FechaVigencia__c <= Date.today() &&
					(seleccionada == null ||
					tasa.FSC_FechaVigencia__c > seleccionada.FSC_FechaVigencia__c)
				)
					seleccionada = tasa;
			}
			if (seleccionada == null)
				throw new AuraHandledException('No hay tasa de venta vigente para convertir ' + codigo + ' a pesos.');
			resultado.tasa = seleccionada.FSC_Tasa__c;
			resultado.fecha = seleccionada.FSC_FechaVigencia__c;
		}
		resultado.monto = monto == null ? null : (monto * resultado.tasa).setScale(2);
		return resultado;
	}

	private static Map<String, Group> consultarGruposElegibles() {
		Set<String> respaldos = new Set<String>();
		for (List<String> nombres : GRUPOS_RESPALDO_ROL.values())
			respaldos.addAll(nombres);
		Map<String, Group> colas = new Map<String, Group>();
		for (Group cola : [
			SELECT Id, DeveloperName
			FROM Group
			WHERE (Type = 'Queue' AND DeveloperName LIKE 'FSC_Cola%') OR DeveloperName IN :respaldos
		]) {
			colas.put(cola.DeveloperName, cola);
		}
		return colas;
	}

	private static void asignarResponsablesInstancia(
		ResidentialLoanApplication cambio,
		String instancia,
		String producto,
		Map<String, Group> colas,
		Map<Id, Set<Id>> miembros,
		Set<Id> usuarios
	) {
		if (instancia == ANALISTA_GERENCIA) {
			Set<Id> candidatosGerencia = new Set<Id>();
			candidatosGerencia.addAll(candidatosRol(colas, miembros, 'Subgerentes', producto));
			candidatosGerencia.addAll(candidatosRol(colas, miembros, 'Gerentes', producto));
			if (candidatosGerencia.isEmpty()) {
				throw new AuraHandledException('Agregue un Subgerente o Gerente activo a las colas de ' + producto + '.');
			}
			Id elegidoGerencia = elegir(candidatosGerencia, 'FSC_ColaSubgerentes_' + producto + ' / FSC_ColaGerentes_' + producto, true);
			cambio.FSC_UsuarioSubgerente__c = elegidoGerencia;
			cambio.FSC_UsuarioGerente__c = elegidoGerencia;
			usuarios.add(elegidoGerencia);
		} else if (instancia == GERENCIA) {
			asignarRol(cambio, 'Subgerentes', producto, colas, miembros, usuarios, true);
			asignarRol(cambio, 'Gerentes', producto, colas, miembros, usuarios, true);
			if (cambio.FSC_UsuarioSubgerente__c == null && cambio.FSC_UsuarioGerente__c == null) {
				throw new AuraHandledException('Agregue un Subgerente o Gerente activo a las colas de ' + producto + '.');
			}
			// Ambos campos deben resolver un usuario; una sola opción disponible sigue siendo válida.
			if (cambio.FSC_UsuarioSubgerente__c == null)
				cambio.FSC_UsuarioSubgerente__c = cambio.FSC_UsuarioGerente__c;
			if (cambio.FSC_UsuarioGerente__c == null)
				cambio.FSC_UsuarioGerente__c = cambio.FSC_UsuarioSubgerente__c;
		} else if (instancia == COMITE_I) {
			Set<Id> candidatosVpEjecutivo = candidatosRol(colas, miembros, 'VPEjecutivo', producto);
			if (!candidatosVpEjecutivo.isEmpty()) {
				asignarRol(cambio, 'VPEjecutivo', producto, colas, miembros, usuarios, true);
				asignarRol(cambio, 'VPBancaEmpresarial', producto, colas, miembros, usuarios, false);
				asignarRol(cambio, 'VPBancaPersonal', producto, colas, miembros, usuarios, false);
				if (cambio.FSC_UsuarioVPBancaEmpresarial__c == null && cambio.FSC_UsuarioVPBancaPersonal__c == null) {
					throw new AuraHandledException('Agregue un VP de Banca activo a las colas de ' + producto + '.');
				}
			} else {
				// Respaldo institucional a FSC_ColaComiteI_<Producto> cuando el ambiente aún no tiene colas VP separadas.
				String colaComiteI = 'FSC_ColaComiteI_' + producto;
				Id representante = elegir(candidatos(colas, miembros, colaComiteI), colaComiteI, true);
				cambio.FSC_UsuarioVPEjecutivo__c = representante;
				cambio.FSC_UsuarioVPBancaEmpresarial__c = representante;
				cambio.FSC_UsuarioVPBancaPersonal__c = representante;
				usuarios.add(representante);
			}
			if (cambio.FSC_UsuarioVPBancaEmpresarial__c == null)
				cambio.FSC_UsuarioVPBancaEmpresarial__c = cambio.FSC_UsuarioVPBancaPersonal__c;
			if (cambio.FSC_UsuarioVPBancaPersonal__c == null)
				cambio.FSC_UsuarioVPBancaPersonal__c = cambio.FSC_UsuarioVPBancaEmpresarial__c;
		} else if (instancia == COMITE_II || instancia == SUPERIOR) {
			String colaComite = 'FSC_ColaComite' + (instancia == COMITE_II ? 'II_' : 'III_') + producto;
			cambio.FSC_UsuarioComite__c = elegir(candidatos(colas, miembros, colaComite), colaComite, true);
			usuarios.add(cambio.FSC_UsuarioComite__c);
		}
	}

	private static Set<Id> candidatosRol(Map<String, Group> colas, Map<Id, Set<Id>> miembros, String rol, String producto) {
		Set<Id> encontrados = new Set<Id>(candidatos(colas, miembros, 'FSC_Cola' + rol + '_' + producto));
		if (encontrados.isEmpty() && GRUPOS_RESPALDO_ROL.containsKey(rol)) {
			for (String respaldo : GRUPOS_RESPALDO_ROL.get(rol)) {
				encontrados.addAll(candidatos(colas, miembros, respaldo));
				if (!encontrados.isEmpty())
					break;
			}
		}
		return encontrados;
	}

	private static void asignarRol(
		ResidentialLoanApplication solicitud,
		String rol,
		String producto,
		Map<String, Group> colas,
		Map<Id, Set<Id>> miembros,
		Set<Id> usuarios,
		Boolean obligatorio
	) {
		String nombre = 'FSC_Cola' + rol + '_' + producto;
		Id usuario = elegir(candidatosRol(colas, miembros, rol, producto), nombre, obligatorio);
		solicitud.put(CAMPOS_ROL.get(rol), usuario);
		if (usuario != null)
			usuarios.add(usuario);
	}

	private static Set<Id> candidatos(Map<String, Group> colas, Map<Id, Set<Id>> miembros, String nombre) {
		return colas.containsKey(nombre) ? miembros.get(colas.get(nombre).Id) : new Set<Id>();
	}

	private static Id elegir(Set<Id> usuarios, String cola, Boolean obligatorio) {
		if (usuarios == null || usuarios.isEmpty()) {
			if (obligatorio)
				throw new AuraHandledException('La cola ' + cola + ' debe tener al menos un usuario activo.');
			return null;
		}
		Long aleatorio = Crypto.getRandomInteger();
		if (aleatorio < 0)
			aleatorio = -aleatorio;
		return new List<Id>(usuarios)[(Integer) Math.mod(aleatorio, usuarios.size())];
	}

	private static Map<Id, Set<Id>> miembrosActivos(List<Group> colas) {
		Set<Id> porConsultar = new Set<Id>();
		for (Group cola : colas)
			porConsultar.add(cola.Id);
		Set<Id> visitados = new Set<Id>();
		Map<Id, Set<Id>> relaciones = new Map<Id, Set<Id>>();
		Set<Id> usuarios = new Set<Id>();
		while (!porConsultar.isEmpty()) {
			Set<Id> lote = porConsultar.clone();
			visitados.addAll(lote);
			porConsultar.clear();
			for (GroupMember miembro : [SELECT GroupId, UserOrGroupId FROM GroupMember WHERE GroupId IN :lote]) {
				if (!relaciones.containsKey(miembro.GroupId))
					relaciones.put(miembro.GroupId, new Set<Id>());
				relaciones.get(miembro.GroupId).add(miembro.UserOrGroupId);
				if (miembro.UserOrGroupId.getSObjectType() == User.SObjectType)
					usuarios.add(miembro.UserOrGroupId);
				else if (!visitados.contains(miembro.UserOrGroupId))
					porConsultar.add(miembro.UserOrGroupId);
			}
		}
		Set<Id> activos = new Map<Id, User>([SELECT Id FROM User WHERE Id IN :usuarios AND IsActive = TRUE]).keySet();
		Map<Id, Set<Id>> resultado = new Map<Id, Set<Id>>();
		for (Group cola : colas) {
			Set<Id> encontrados = new Set<Id>();
			expandir(cola.Id, relaciones, new Set<Id>(), encontrados);
			encontrados.retainAll(activos);
			resultado.put(cola.Id, encontrados);
		}
		return resultado;
	}

	private static void expandir(Id grupo, Map<Id, Set<Id>> relaciones, Set<Id> visitados, Set<Id> usuarios) {
		if (visitados.contains(grupo))
			return;
		visitados.add(grupo);
		if (!relaciones.containsKey(grupo))
			return;
		for (Id miembro : relaciones.get(grupo)) {
			if (miembro.getSObjectType() == User.SObjectType)
				usuarios.add(miembro);
			else
				expandir(miembro, relaciones, visitados, usuarios);
		}
	}

	private static void compartir(Map<Id, Set<Id>> responsables) {
		Set<Id> ids = responsables.keySet();
		Set<String> existentes = new Set<String>();
		for (ResidentialLoanApplicationShare acceso : [SELECT ParentId, UserOrGroupId FROM ResidentialLoanApplicationShare WHERE ParentId IN :ids]) {
			existentes.add(acceso.ParentId + ':' + acceso.UserOrGroupId);
		}
		List<ResidentialLoanApplicationShare> accesos = new List<ResidentialLoanApplicationShare>();
		for (Id solicitud : ids)
			for (Id usuario : responsables.get(solicitud)) {
				if (!existentes.contains(solicitud + ':' + usuario))
					accesos.add(
						new ResidentialLoanApplicationShare(ParentId = solicitud, UserOrGroupId = usuario, AccessLevel = 'Edit', RowCause = 'Manual')
					);
			}
		for (Database.SaveResult resultado : Database.insert(accesos, false)) {
			if (
				!resultado.isSuccess() &&
				resultado.getErrors()[0].getStatusCode() != StatusCode.FIELD_INTEGRITY_EXCEPTION &&
				resultado.getErrors()[0].getStatusCode() != StatusCode.INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY
			) {
				throw new AuraHandledException('No se pudo compartir la solicitud: ' + resultado.getErrors()[0].getMessage());
			}
		}
	}

	public static String pasoPendiente(Id procesoId) {
		List<ProcessInstanceNode> pasos = [
			SELECT ProcessNode.DeveloperName
			FROM ProcessInstanceNode
			WHERE ProcessInstanceId = :procesoId AND NodeStatus = 'Pending'
			ORDER BY CreatedDate DESC
			LIMIT 1
		];
		return pasos.isEmpty() ? '' : pasos[0].ProcessNode.DeveloperName;
	}

	public static String rol(String paso) {
		return new Map<String, String>{
				'Analista' => 'Analista de Crédito',
				'SubgerenteOGerente' => 'Subgerente o Gerente',
				'Subgerente' => 'Subgerente',
				'Gerente' => 'Gerente de Análisis de Créditos Personales',
				'VPEjecutivo' => 'VP Ejecutivo',
				'VPBanca' => 'VP Banca Empresarial o VP Banca Personal',
				'ComiteII' => 'Representante Comité II',
				'ComiteSuperior' => 'Representante Comité Superior'
			}
			.get(paso);
	}

	public static Set<Id> usuariosPermitidos(Id solicitudId, String paso) {
		ResidentialLoanApplication solicitud = [
			SELECT RecordType.DeveloperName, FSC_DebeRevisarSupervisor__c
			FROM ResidentialLoanApplication
			WHERE Id = :solicitudId
		];
		if (paso == 'Analista' && solicitud.FSC_DebeRevisarSupervisor__c)
			paso = 'Supervisor';
		String producto = solicitud.RecordType.DeveloperName.substringAfter('FSC_Solicitud_Credito_');
		Map<String, List<String>> nombresPorPaso = new Map<String, List<String>>{
			'Analista' => new List<String>{ 'AnalistasDeCredito' },
			'AnalistaOriginal' => new List<String>{ 'AnalistasDeCredito' },
			'Supervisor' => new List<String>{ 'Supervisores' },
			'SubgerenteOGerente' => new List<String>{ 'Subgerentes', 'Gerentes' },
			'Subgerente' => new List<String>{ 'Subgerentes' },
			'Gerente' => new List<String>{ 'Gerentes' },
			'VPEjecutivo' => new List<String>{ 'VPEjecutivo' },
			'VPBanca' => new List<String>{ 'VPBancaEmpresarial', 'VPBancaPersonal' },
			'ComiteII' => new List<String>{ 'ComiteII' },
			'ComiteSuperior' => new List<String>{ 'ComiteIII' }
		};
		Set<String> nombres = new Set<String>();
		for (String nombre : nombresPorPaso.get(paso)) {
			nombres.add('FSC_Cola' + nombre + '_' + producto);
			if (GRUPOS_RESPALDO_ROL.containsKey(nombre))
				nombres.addAll(GRUPOS_RESPALDO_ROL.get(nombre));
		}
		List<Group> colas = [SELECT Id, DeveloperName FROM Group WHERE DeveloperName IN :nombres];
		Set<Id> usuarios = new Set<Id>();
		for (Set<Id> miembros : miembrosActivos(colas).values())
			usuarios.addAll(miembros);
		return usuarios;
	}

	public static Boolean esSubetapaPreviaAComite(String subetapaAnalisis, Boolean documentacionValidadaAnalista) {
		String subetapaEfectiva = String.isBlank(subetapaAnalisis)
			? (documentacionValidadaAnalista == true ? 'Realizar Evaluación' : 'Validación de Documentos')
			: subetapaAnalisis;
		return SUBETAPAS_PREVIAS_COMITE.contains(subetapaEfectiva);
	}

	public static void cambiarInstanciaManual(Id solicitudId, String nuevaInstancia, String motivo, Id ejecutorUserId) {
		if (solicitudId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}
		if (String.isBlank(nuevaInstancia) || !new Set<String>(TODAS_INSTANCIAS).contains(nuevaInstancia.trim())) {
			throw new AuraHandledException('Seleccione una instancia o comité de aprobación válido.');
		}
		if (String.isBlank(motivo)) {
			throw new AuraHandledException('Debe ingresar el motivo del cambio de instancia.');
		}
		String motivoLimpio = motivo.trim();
		if (motivoLimpio.length() > 1000) {
			throw new AuraHandledException('El motivo no puede exceder 1000 caracteres.');
		}
		String instanciaDestino = nuevaInstancia.trim();

		ResidentialLoanApplication solicitud = [
			SELECT
				Id,
				Status,
				RecordType.DeveloperName,
				FSC_Subestado__c,
				FSC_SubetapaAnalisis__c,
				FSC_DocumentacionValidadaAnalista__c,
				FSC_InstanciaAprobacion__c,
				FSC_InstanciaOriginal__c,
				FSC_CreditoAprobado__c,
				FSC_Aprobado_con_Condiciones__c,
				FSC_SolicitudAprobadaPorComite__c,
				FSC_RevisionAnalistaCompleta__c,
				FSC_DebeRevisarComite__c
			FROM ResidentialLoanApplication
			WHERE Id = :solicitudId
			FOR UPDATE
		];

		if (
			solicitud.Status != 'En proceso' ||
			solicitud.FSC_Subestado__c != 'Análisis de crédito' ||
			solicitud.FSC_CreditoAprobado__c == true ||
			solicitud.FSC_Aprobado_con_Condiciones__c == true ||
			solicitud.FSC_SolicitudAprobadaPorComite__c == true ||
			solicitud.FSC_RevisionAnalistaCompleta__c == true ||
			solicitud.FSC_DebeRevisarComite__c == true ||
			!esSubetapaPreviaAComite(solicitud.FSC_SubetapaAnalisis__c, solicitud.FSC_DocumentacionValidadaAnalista__c)
		) {
			throw new AuraHandledException(
				'Solo es posible cambiar el comité o instancia mientras la solicitud esté en Análisis de crédito antes de ingresar a aprobación de Comité.'
			);
		}

		List<ProcessInstanceWorkitem> pendientes = [
			SELECT Id, ProcessInstanceId, ProcessInstance.ProcessDefinition.DeveloperName
			FROM ProcessInstanceWorkitem
			WHERE ProcessInstance.TargetObjectId = :solicitudId
		];
		if (pendientes.isEmpty()) {
			throw new AuraHandledException('La solicitud no tiene un proceso de aprobación de análisis activo.');
		}
		for (ProcessInstanceWorkitem wi : pendientes) {
			String procesoDev = wi.ProcessInstance.ProcessDefinition.DeveloperName;
			if (procesoDev == PROCESO && pasoPendiente(wi.ProcessInstanceId) != 'Analista') {
				throw new AuraHandledException('La solicitud ya ingresó a la etapa de aprobación de Comité o Gerencia y no puede cambiarse.');
			}
			if (procesoDev == 'FSC_ComiteDeCredito') {
				throw new AuraHandledException('La solicitud ya ingresó a la etapa de aprobación de Comité y no puede cambiarse.');
			}
		}

		if (solicitud.FSC_InstanciaAprobacion__c == instanciaDestino) {
			throw new AuraHandledException('La solicitud ya tiene asignada la instancia ' + instanciaDestino + '.');
		}

		String producto = solicitud.RecordType.DeveloperName.substringAfter('FSC_Solicitud_Credito_');
		if (!new Set<String>{ 'Consumo', 'Hipotecario', 'Vehiculo', 'PYME' }.contains(producto)) {
			throw new AuraHandledException('Este tipo de solicitud no utiliza la matriz de instancias de aprobación.');
		}

		Map<String, Group> colas = consultarGruposElegibles();
		Map<Id, Set<Id>> miembros = miembrosActivos(colas.values());
		Set<Id> usuarios = new Set<Id>();

		Id actorCambio = ejecutorUserId != null ? ejecutorUserId : UserInfo.getUserId();
		String instanciaAnterior = String.isBlank(solicitud.FSC_InstanciaAprobacion__c) ? 'Sin instancia' : solicitud.FSC_InstanciaAprobacion__c;
		String instanciaOriginal = String.isBlank(solicitud.FSC_InstanciaOriginal__c)
			? solicitud.FSC_InstanciaAprobacion__c
			: solicitud.FSC_InstanciaOriginal__c;

		ResidentialLoanApplication cambio = new ResidentialLoanApplication(
			Id = solicitud.Id,
			FSC_InstanciaAprobacion__c = instanciaDestino,
			FSC_InstanciaAsignadaManual__c = true,
			FSC_InstanciaOriginal__c = instanciaOriginal,
			FSC_MotivoCambioInstancia__c = motivoLimpio,
			FSC_UsuarioCambioInstancia__c = actorCambio,
			FSC_FechaCambioInstancia__c = System.now(),
			FSC_UsuarioSubgerente__c = null,
			FSC_UsuarioGerente__c = null,
			FSC_UsuarioVPEjecutivo__c = null,
			FSC_UsuarioVPBancaEmpresarial__c = null,
			FSC_UsuarioVPBancaPersonal__c = null,
			FSC_UsuarioComite__c = null
		);

		asignarResponsablesInstancia(cambio, instanciaDestino, producto, colas, miembros, usuarios);
		update cambio;
		if (!usuarios.isEmpty()) {
			compartir(new Map<Id, Set<Id>>{ solicitud.Id => usuarios });
		}

		insert new FSC_HistorialDevolucionCredito__c(
			FSC_SolicitudDeCredito__c = solicitud.Id,
			FSC_NumeroDevolucion__c = 0,
			FSC_TipoEvento__c = 'Cambio de Comité / Instancia',
			FSC_FechaHora__c = System.now(),
			FSC_UsuarioEjecutor__c = actorCambio,
			FSC_RolOrigen__c = 'Gerencia / Subgerencia de Crédito',
			FSC_Comentarios__c = ('Cambio manual de instancia: ' + instanciaAnterior + ' → ' + instanciaDestino + '. Motivo: ' + motivoLimpio)
				.abbreviate(4000)
		);
	}

	public static Boolean reasignarAnalisis(Id solicitudId, Boolean enviarASupervisor, String motivo) {
		List<ProcessInstanceWorkitem> pendientes = [
			SELECT Id, ActorId, ProcessInstanceId
			FROM ProcessInstanceWorkitem
			WHERE ProcessInstance.TargetObjectId = :solicitudId AND ProcessInstance.ProcessDefinition.DeveloperName = :PROCESO
		];
		if (pendientes.isEmpty())
			return false;
		if (pendientes.size() != 1 || pasoPendiente(pendientes[0].ProcessInstanceId) != 'Analista') {
			throw new AuraHandledException('El reemplazo por Supervisor solo corresponde a la decisión inicial de análisis.');
		}
		Boolean esAdmin = FeatureManagement.checkPermission('FSC_CP_Administrador');
		String permiso = enviarASupervisor ? 'FSC_CP_Analista_Credito' : 'FSC_CP_Supervisor';
		if (!esAdmin && (pendientes[0].ActorId != UserInfo.getUserId() || !FeatureManagement.checkPermission(permiso))) {
			throw new AuraHandledException('Solo el responsable de esta decisión o un administrador puede cambiar esta revisión.');
		}
		ResidentialLoanApplication solicitud = [
			SELECT
				Id,
				FSC_UsuarioAnalista__c,
				FSC_UsuarioSupervisor__c,
				FSC_DebeRevisarSupervisor__c,
				FSC_DocumentacionValidadaAnalista__c,
				FSC_Subestado__c
			FROM ResidentialLoanApplication
			WHERE Id = :solicitudId
			FOR UPDATE
		];
		if (solicitud.FSC_Subestado__c != 'Análisis de crédito' || !solicitud.FSC_DocumentacionValidadaAnalista__c) {
			throw new AuraHandledException('Debe validar la documentación de análisis antes de cambiar al responsable.');
		}
		if (solicitud.FSC_DebeRevisarSupervisor__c == enviarASupervisor) {
			throw new AuraHandledException(
				enviarASupervisor ? 'La decisión ya está en revisión de Supervisor.' : 'La decisión no está asignada a Supervisor.'
			);
		}
		Set<Id> permitidos = usuariosPermitidos(solicitudId, enviarASupervisor ? 'Supervisor' : 'AnalistaOriginal');
		Id responsable = enviarASupervisor ? solicitud.FSC_UsuarioSupervisor__c : solicitud.FSC_UsuarioAnalista__c;
		if (!permitidos.contains(responsable))
			responsable = elegir(permitidos, enviarASupervisor ? 'Supervisores del producto' : 'Analistas del producto', true);
		if (enviarASupervisor) {
			// Se conserva al analista original para una eventual devolución.
			solicitud.FSC_UsuarioAnalista__c = pendientes[0].ActorId;
			solicitud.FSC_UsuarioSupervisor__c = responsable;
		} else {
			solicitud.FSC_UsuarioAnalista__c = responsable;
			solicitud.FSC_ObservacionSupervisor__c = motivo;
		}
		solicitud.FSC_DebeRevisarSupervisor__c = enviarASupervisor;
		update solicitud;
		compartir(new Map<Id, Set<Id>>{ solicitudId => new Set<Id>{ responsable } });
		if (pendientes[0].ActorId != responsable) {
			update new ProcessInstanceWorkitem(Id = pendientes[0].Id, ActorId = responsable);
		}
		return true;
	}

	public static void completarAprobacion(List<ResidentialLoanApplication> solicitudes, Map<Id, ResidentialLoanApplication> anteriores) {
		for (ResidentialLoanApplication solicitud : solicitudes) {
			ResidentialLoanApplication anterior = anteriores.get(solicitud.Id);
			Boolean decisionAnalista = solicitud.FSC_RevisionAnalistaCompleta__c && anterior.FSC_RevisionAnalistaCompleta__c != true;
			Boolean aprobacionFinal = solicitud.FSC_CreditoAprobado__c && anterior.FSC_CreditoAprobado__c != true;
			if (decisionAnalista && String.isNotBlank(solicitud.FSC_InstanciaAprobacion__c))
				solicitud.FSC_DebeRevisarSupervisor__c = false;
			if (String.isNotBlank(solicitud.FSC_InstanciaAprobacion__c) && (decisionAnalista || aprobacionFinal)) {
				Cotizacion cotizacion = cotizar(solicitud.FSC_MontoComite__c ?? solicitud.FSC_Monto__c, solicitud.FSC_Moneda__c);
				String producto = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosById()
					.get(solicitud.RecordTypeId)
					.getDeveloperName()
					.substringAfter('FSC_Solicitud_Credito_');
				if (
					solicitud.FSC_InstanciaAsignadaManual__c != true &&
					resolverInstancia(producto, cotizacion.monto) != solicitud.FSC_InstanciaAprobacion__c
				) {
					solicitud.addError(
						'La tasa de cambio modificó la instancia requerida. Devuelva la solicitud a Negocio para recalcular sus aprobaciones.'
					);
				}
				solicitud.FSC_MontoInstanciaDOP__c = cotizacion.monto;
				solicitud.FSC_TasaInstancia__c = cotizacion.tasa;
				solicitud.FSC_FechaTasaInstancia__c = cotizacion.fecha;
			}
			if (
				solicitud.FSC_RevisionAnalistaCompleta__c &&
				anterior.FSC_RevisionAnalistaCompleta__c != true &&
				!solicitud.FSC_DocumentacionValidadaAnalista__c
			) {
				solicitud.addError('Debe validar la documentación antes de registrar la decisión del analista.');
			}
			Boolean soloCambioAsignacion =
				(solicitud.FSC_UsuarioAnalista__c != anterior.FSC_UsuarioAnalista__c ||
				solicitud.FSC_UsuarioSupervisor__c != anterior.FSC_UsuarioSupervisor__c ||
				solicitud.FSC_DebeRevisarSupervisor__c != anterior.FSC_DebeRevisarSupervisor__c ||
				solicitud.FSC_InstanciaAprobacion__c != anterior.FSC_InstanciaAprobacion__c ||
				solicitud.FSC_InstanciaAsignadaManual__c != anterior.FSC_InstanciaAsignadaManual__c) &&
				solicitud.FSC_Monto__c == anterior.FSC_Monto__c &&
				solicitud.FSC_Moneda__c == anterior.FSC_Moneda__c &&
				solicitud.RecordTypeId == anterior.RecordTypeId;
			if (
				!soloCambioAsignacion &&
				String.isNotBlank(anterior.FSC_InstanciaAprobacion__c) &&
				anterior.FSC_Subestado__c == 'Análisis de crédito' &&
				solicitud.FSC_Subestado__c == 'Análisis de crédito' &&
				(solicitud.FSC_Monto__c != anterior.FSC_Monto__c ||
				 solicitud.FSC_MontoComite__c != anterior.FSC_MontoComite__c ||
				solicitud.FSC_Moneda__c != anterior.FSC_Moneda__c ||
				solicitud.RecordTypeId != anterior.RecordTypeId)
			) {
				solicitud.addError(
					'Devuelva la solicitud a Negocio antes de modificar el monto, la moneda o el tipo de crédito y recalcular su instancia.'
				);
			}
			if (solicitud.FSC_CreditoAprobado__c && anterior.FSC_CreditoAprobado__c != true) {
				solicitud.FSC_FechaAprobacionCredito__c = System.now();
				solicitud.FSC_FechaYHoraAprobacionComite__c = System.now();
				solicitud.FSC_FechaAprobacion__c = Date.today();
				solicitud.FSC_AprobadorFinal__c = UserInfo.getUserId();
				solicitud.FSC_SolicitudAprobadaPorComite__c = solicitud.FSC_InstanciaAprobacion__c?.startsWith('Comité');
				solicitud.FSC_MontoAprobado__c = solicitud.FSC_MontoAprobado__c == null ? solicitud.FSC_Monto__c : solicitud.FSC_MontoAprobado__c;
				solicitud.FSC_PlazoMesesAprobado__c = solicitud.FSC_PlazoMesesAprobado__c == null
					? (String.isBlank(solicitud.FSC_Plazo_meses__c) ? null : Decimal.valueOf(solicitud.FSC_Plazo_meses__c))
					: solicitud.FSC_PlazoMesesAprobado__c;
				solicitud.FSC_TasaInteresAprobada__c = solicitud.FSC_TasaInteresAprobada__c == null
					? solicitud.FSC_TasaInteres__c
					: solicitud.FSC_TasaInteresAprobada__c;
				Decimal plazoSolicitado = String.isBlank(solicitud.FSC_Plazo_meses__c)
					? solicitud.FSC_PlazoMeses__c
					: Decimal.valueOf(solicitud.FSC_Plazo_meses__c);
				if (
					solicitud.FSC_CuotaAprobada__c == null &&
					solicitud.FSC_Monto_De_La_Cuota__c != null &&
					solicitud.FSC_MontoAprobado__c == solicitud.FSC_Monto__c &&
					solicitud.FSC_PlazoMesesAprobado__c == plazoSolicitado &&
					solicitud.FSC_TasaInteresAprobada__c == solicitud.FSC_TasaInteres__c
				) {
					solicitud.FSC_CuotaAprobada__c = solicitud.FSC_Monto_De_La_Cuota__c;
				}
				solicitud.FSC_CodigoAprobacion__c = new Map<String, String>{
						ANALISTA => '03',
						ANALISTA_GERENCIA => '14',
						GERENCIA => '15',
						COMITE_I => '10',
						COMITE_II => '16',
						SUPERIOR => '12'
					}
					.get(solicitud.FSC_InstanciaAprobacion__c);
			}
		}
	}
}