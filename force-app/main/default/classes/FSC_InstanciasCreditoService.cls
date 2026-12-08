public without sharing class FSC_InstanciasCreditoService {
	public static final String PROCESO = 'FSC_InstanciasAprobacionCredito';
    public static final String PROCESO_COMERCIAL = 'FSC_InstanciasCreditoComercial';
    private static final Set<String> PROCESOS = new Set<String>{PROCESO, PROCESO_COMERCIAL};
    public static Boolean esProcesoInstancias(String nombre) { return PROCESOS.contains(nombre); }
	public static final String ANALISTA = 'Analista';
	public static final String ANALISTA_GERENCIA = 'Analista + Subgerente o Gerente';
	public static final String GERENCIA = 'Subgerente + Gerente';
	public static final String COMITE_I = 'Comité I';
	public static final String COMITE_II = 'Comité II';
	public static final String SUPERIOR = 'Comité Superior';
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
        Set<Id> comercialesIds = new Set<Id>();
		Set<Id> pendientes = new Set<Id>();
		for (ProcessInstance proceso : [SELECT TargetObjectId FROM ProcessInstance WHERE TargetObjectId IN :ids AND Status = 'Pending']) {
			pendientes.add(proceso.TargetObjectId);
		}
		Map<String, Group> colas = new Map<String, Group>();
		for (Group cola : [SELECT Id, DeveloperName FROM Group WHERE Type = 'Queue' AND DeveloperName LIKE 'FSC_Cola%']) {
			colas.put(cola.DeveloperName, cola);
		}
		Map<Id, Set<Id>> miembros = miembrosActivos(colas.values());
        Map<String,Set<Id>> candidatosComerciales = new Map<String,Set<Id>>();
        Set<Id> conGarantias = new Set<Id>();
        for (FSC_Garantia__c g : [SELECT FSC_Residential_Loan_Application__c FROM FSC_Garantia__c WHERE FSC_Residential_Loan_Application__c IN :ids]) conGarantias.add(g.FSC_Residential_Loan_Application__c);
        for (LoanApplicationAsset g : [SELECT LoanApplicationId FROM LoanApplicationAsset WHERE LoanApplicationId IN :ids]) conGarantias.add(g.LoanApplicationId);
		List<ResidentialLoanApplication> cambios = new List<ResidentialLoanApplication>();
		Map<Id, Set<Id>> responsables = new Map<Id, Set<Id>>();
		for (ResidentialLoanApplication solicitud : [
			SELECT Id, RecordType.DeveloperName, FSC_Monto__c, FSC_Moneda__c, FSC_UsuarioAnalista__c, FSC_Subestado__c, FSC_DebeRevisarSupervisor__c, FSC_Aplica_Garantia__c, FSC_DeudaConsolidadaBV__c, FSC_Grupo_de_Empresa__c
			FROM ResidentialLoanApplication
			WHERE Id IN :ids
		]) {
			if (pendientes.contains(solicitud.Id))
				continue;
			String producto = solicitud.RecordType.DeveloperName.substringAfter('FSC_Solicitud_Credito_');
			if (!new Set<String>{ 'Consumo', 'Hipotecario', 'Vehiculo', 'PYME', 'Comercial' }.contains(producto))
				continue;
            if (producto == 'Comercial') comercialesIds.add(solicitud.Id);
            if (producto == 'Comercial') validarCasoComercial(solicitud, conGarantias.contains(solicitud.Id));
			Cotizacion cotizacion = cotizar(solicitud.FSC_Monto__c, solicitud.FSC_Moneda__c);
			String instancia = resolverInstancia(producto, cotizacion.monto);
            if (producto == 'Comercial' && instancia == null) throw new AsignacionComercialPendienteException('P08: importe comercial fuera de los tramos confirmados o entre límites. No se asignará otra instancia por defecto.');
			ResidentialLoanApplication cambio = new ResidentialLoanApplication(
				Id = solicitud.Id,
				FSC_Subestado__c = 'Análisis de crédito',
				FSC_InstanciaAprobacion__c = instancia,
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
			Set<Id> analistas = producto == 'Comercial' ? candidatosComerciales('Analista', candidatosComerciales) : candidatos(colas, miembros, colaAnalista);
			cambio.FSC_UsuarioAnalista__c = analistas.contains(solicitud.FSC_UsuarioAnalista__c)
				? solicitud.FSC_UsuarioAnalista__c
				: elegir(analistas, colaAnalista, true);
			usuarios.add(cambio.FSC_UsuarioAnalista__c);
            if (producto == 'Comercial') {
                String paso = instancia == 'Instancia D' ? 'InstanciaD' : (instancia == COMITE_I ? 'ComiteI' : (instancia == COMITE_II ? 'ComiteII' : 'ComiteSuperior'));
                cambio.FSC_UsuarioComite__c = elegir(candidatosComerciales(paso,candidatosComerciales), 'FSC_Cola' + ROLES_COMERCIALES.get(paso) + '_Comercial (requiere FSC_CP_Comite_Credito)',true);
                usuarios.add(cambio.FSC_UsuarioComite__c);
            } else if (instancia == ANALISTA_GERENCIA) {
				Set<Id> candidatosGerencia = new Set<Id>();
				candidatosGerencia.addAll(candidatos(colas, miembros, 'FSC_ColaSubgerentes_' + producto));
				candidatosGerencia.addAll(candidatos(colas, miembros, 'FSC_ColaGerentes_' + producto));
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
				asignarRol(cambio, 'VPEjecutivo', producto, colas, miembros, usuarios, true);
				asignarRol(cambio, 'VPBancaEmpresarial', producto, colas, miembros, usuarios, false);
				asignarRol(cambio, 'VPBancaPersonal', producto, colas, miembros, usuarios, false);
				if (cambio.FSC_UsuarioVPBancaEmpresarial__c == null && cambio.FSC_UsuarioVPBancaPersonal__c == null) {
					throw new AuraHandledException('Agregue un VP de Banca activo a las colas de ' + producto + '.');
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
			envio.setProcessDefinitionNameOrId(cambio.FSC_InstanciaAprobacion__c != null && comercialesIds.contains(cambio.Id) ? PROCESO_COMERCIAL : PROCESO);
			envio.setComments('Instancia: ' + cambio.FSC_InstanciaAprobacion__c + '. Aprobaciones en orden secuencial.');
			envios.add(envio);
		}
		for (Approval.ProcessResult resultado : Approval.process(envios)) {
			if (!resultado.isSuccess())
				throw new AuraHandledException('No se pudo iniciar la aprobación: ' + resultado.getErrors()[0].getMessage());
		}
	}

	public static String resolverInstancia(String producto, Decimal monto) {
        if (producto == 'Comercial') return instanciaGeneralComercial(monto);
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
		Id usuario = elegir(candidatos(colas, miembros, nombre), nombre, obligatorio);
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
				'InstanciaD' => 'Representante Instancia D',
                    'ComiteIComercial' => 'Representante Comité I',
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
        if (solicitud.RecordType.DeveloperName == 'FSC_Solicitud_Credito_Comercial')
            return usuariosComerciales(paso == 'Analista' && solicitud.FSC_DebeRevisarSupervisor__c ? 'Supervisor' : paso);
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
		for (String nombre : nombresPorPaso.get(paso))
			nombres.add('FSC_Cola' + nombre + '_' + producto);
		List<Group> colas = [SELECT Id, DeveloperName FROM Group WHERE DeveloperName IN :nombres AND Type = 'Queue'];
		Set<Id> usuarios = new Set<Id>();
		for (Set<Id> miembros : miembrosActivos(colas).values())
			usuarios.addAll(miembros);
		return usuarios;
	}

	public static Boolean reasignarAnalisis(Id solicitudId, Boolean enviarASupervisor, String motivo) {
		List<ProcessInstanceWorkitem> pendientes = [
			SELECT Id, ActorId, ProcessInstanceId
			FROM ProcessInstanceWorkitem
			WHERE ProcessInstance.TargetObjectId = :solicitudId AND ProcessInstance.ProcessDefinition.DeveloperName IN :PROCESOS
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
        Set<Id> revisarComerciales = new Set<Id>();
        Map<Id,Schema.RecordTypeInfo> tipos = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosById();
        for (ResidentialLoanApplication r : solicitudes) {
            ResidentialLoanApplication old = anteriores.get(r.Id);
            if (tipos.containsKey(r.RecordTypeId) && tipos.get(r.RecordTypeId).getDeveloperName() == 'FSC_Solicitud_Credito_Comercial' &&
                ((r.FSC_RevisionAnalistaCompleta__c && !old.FSC_RevisionAnalistaCompleta__c) || (r.FSC_CreditoAprobado__c && !old.FSC_CreditoAprobado__c))) revisarComerciales.add(r.Id);
        }
        Set<Id> garantiasComerciales = new Set<Id>();
        if (!revisarComerciales.isEmpty()) {
            for (FSC_Garantia__c g : [SELECT FSC_Residential_Loan_Application__c FROM FSC_Garantia__c WHERE FSC_Residential_Loan_Application__c IN :revisarComerciales]) garantiasComerciales.add(g.FSC_Residential_Loan_Application__c);
            for (LoanApplicationAsset g : [SELECT LoanApplicationId FROM LoanApplicationAsset WHERE LoanApplicationId IN :revisarComerciales]) garantiasComerciales.add(g.LoanApplicationId);
            for (ResidentialLoanApplication r : solicitudes) if (revisarComerciales.contains(r.Id)) {
                try { validarCasoComercial(r,garantiasComerciales.contains(r.Id)); }
                catch (AsignacionComercialPendienteException ex) { r.addError(ex.getMessage()); }
            }
        }
		for (ResidentialLoanApplication solicitud : solicitudes) {
			ResidentialLoanApplication anterior = anteriores.get(solicitud.Id);
			Boolean decisionAnalista = solicitud.FSC_RevisionAnalistaCompleta__c && anterior.FSC_RevisionAnalistaCompleta__c != true;
			Boolean aprobacionFinal = solicitud.FSC_CreditoAprobado__c && anterior.FSC_CreditoAprobado__c != true;
			if (decisionAnalista && String.isNotBlank(solicitud.FSC_InstanciaAprobacion__c))
				solicitud.FSC_DebeRevisarSupervisor__c = false;
			if (String.isNotBlank(solicitud.FSC_InstanciaAprobacion__c) && (decisionAnalista || aprobacionFinal)) {
				Cotizacion cotizacion = cotizar(solicitud.FSC_Monto__c, solicitud.FSC_Moneda__c);
				String producto = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosById()
					.get(solicitud.RecordTypeId)
					.getDeveloperName()
					.substringAfter('FSC_Solicitud_Credito_');
                if (producto == 'Comercial' && solicitud.FSC_Moneda__c != '1' && solicitud.FSC_Moneda__c != 'DOP') solicitud.addError('P08: cotización comercial pendiente de definición.');
				if (resolverInstancia(producto, cotizacion.monto) != solicitud.FSC_InstanciaAprobacion__c) {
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
			if (
				String.isNotBlank(anterior.FSC_InstanciaAprobacion__c) &&
				anterior.FSC_Subestado__c == 'Análisis de crédito' &&
				solicitud.FSC_Subestado__c == 'Análisis de crédito' &&
				(solicitud.FSC_Monto__c != anterior.FSC_Monto__c ||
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
				solicitud.FSC_SolicitudAprobadaPorComite__c = solicitud.FSC_InstanciaAprobacion__c?.startsWith('Comité') || solicitud.FSC_InstanciaAprobacion__c == 'Instancia D';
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

    private static final Map<String,String> ROLES_COMERCIALES = new Map<String,String>{
        'Analista'=>'AnalistasDeCredito', 'AnalistaOriginal'=>'AnalistasDeCredito', 'Supervisor'=>'Supervisores',
        'Instancia D'=>'InstanciaD', 'InstanciaD'=>'InstanciaD', 'Comité I'=>'ComiteI', 'ComiteI'=>'ComiteI', 'ComiteIComercial'=>'ComiteI',
        'Comité II'=>'ComiteII', 'ComiteII'=>'ComiteII', 'Comité Superior'=>'ComiteIII', 'ComiteSuperior'=>'ComiteIII'};
    private static String instanciaGeneralComercial(Decimal monto) {
        if (monto == null) return null;
        if (monto >= 500000 && monto <= 5000000) return 'Instancia D';
        if (monto >= 5000001 && monto <= 15000000) return 'Comité I';
        if (monto >= 15000001 && monto <= 40000000) return 'Comité II';
        if (monto >= 40000001 && monto <= 100000000) return 'Comité Superior';
        return null;
    }
    @TestVisible
    private static Set<Id> usuariosComerciales(String paso) {
        String role = ROLES_COMERCIALES.get(paso);
        if (role == null) return new Set<Id>();
        String name = 'FSC_Cola' + role + '_Comercial';
        List<Group> queues = [SELECT Id FROM Group WHERE Type='Queue' AND DeveloperName=:name];
        if (queues.isEmpty()) return new Set<Id>();
        String permissionName = role == 'AnalistasDeCredito' ? 'FSC_CP_Analista_Credito' :
            (role == 'Supervisores' ? 'FSC_CP_Supervisor' : 'FSC_CP_Comite_Credito');
        return FSC_RandomQueueApproverAction.eligibleUsers(queues[0].Id, permissionName);
    }
    public class AsignacionComercialPendienteException extends Exception {}
    private static Set<Id> candidatosComerciales(String paso, Map<String,Set<Id>> cache) {
        if (!cache.containsKey(paso)) cache.put(paso,usuariosComerciales(paso));
        return cache.get(paso);
    }
    @TestVisible
    private static void validarCasoComercial(ResidentialLoanApplication r, Boolean tieneGarantias) {
        if (r.FSC_Moneda__c != '1' && r.FSC_Moneda__c != 'DOP')
            throw new AsignacionComercialPendienteException('P08: falta confirmar la fuente y vigencia de la cotización comercial.');
        if (tieneGarantias || r.FSC_Aplica_Garantia__c)
            throw new AsignacionComercialPendienteException('P08: confirmar clasificación y elegibilidad de la ruta comercial con garantías antes del envío.');
        if (r.FSC_DeudaConsolidadaBV__c == null || r.FSC_DeudaConsolidadaBV__c > 0 || String.isNotBlank(r.FSC_Grupo_de_Empresa__c))
            throw new AsignacionComercialPendienteException('P08: confirmar exposición comparable del deudor o grupo antes del envío comercial.');
    }
}