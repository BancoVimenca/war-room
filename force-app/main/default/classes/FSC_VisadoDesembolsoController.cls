public without sharing class FSC_VisadoDesembolsoController {
	@TestVisible
	private static Boolean testBypassPermissions = false;

	private static final String PERMISO_ADMINISTRADOR = 'FSC_CP_Administrador';
	private static final String PERMISO_SUPERVISOR = 'FSC_CP_Supervisor';
	private static final String PERMISO_DESEMBOLSO_CREDITOS = 'FSC_CP_Desembolso_Creditos';
	private static final String PERMISO_CONTROL_DOCUMENTOS = 'FSC_CP_Recepcion_Control_Documentos';

	private static final String SUBESTADO_DOCS_DESEMBOLSO = 'Documentación para desembolso y firmas';
	private static final String SUBESTADO_PENDIENTE_PLANILLA = 'Pendiente planilla de desembolso';
	private static final String PROCESO_RECEPCION_DOCS_DESEMBOLSO = 'FSC_RecepcionDocsDesembolso';

	private static final Set<String> COLAS_CONTROL_DOCS = new Set<String>{
		'FSC_AprobadoresRecepcionYControlDeDocs',
		'FSC_ColaRecepcionYControlDeDocumentos'
	};
	private static final Set<String> COLAS_GESTION_PLANILLAS = new Set<String>{
		'FSC_GestionPlanillasDeDesembolso'
	};

	@AuraEnabled(cacheable=true)
	public static List<Map<String, String>> getUsuariosControlDocumentos(Id residentialLoanApplicationId) {
		validarPermisoVisadoOSupervisorOAdmin();
		validarSolicitudEnSubestado(residentialLoanApplicationId, SUBESTADO_DOCS_DESEMBOLSO);
		return opcionesUsuariosColas(COLAS_CONTROL_DOCS);
	}

	@AuraEnabled
	public static void reasignarControlDocumentos(Id residentialLoanApplicationId, Id newActorId) {
		validarPermisoVisadoOSupervisorOAdmin();
		if (residentialLoanApplicationId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}
		if (newActorId == null) {
			throw new AuraHandledException('Debe seleccionar un usuario.');
		}
		validarSolicitudEnSubestado(residentialLoanApplicationId, SUBESTADO_DOCS_DESEMBOLSO);
		if (!testBypassPermissions) {
			validarUsuarioEnColas(COLAS_CONTROL_DOCS, newActorId, 'Recepción y control de documentos');
		}

		List<ProcessInstanceWorkitem> workItems = [
			SELECT Id
			FROM ProcessInstanceWorkitem
			WHERE
				ProcessInstance.TargetObjectId = :residentialLoanApplicationId
				AND ProcessInstance.Status = 'Pending'
				AND ProcessInstance.ProcessDefinition.DeveloperName = :PROCESO_RECEPCION_DOCS_DESEMBOLSO
			ORDER BY CreatedDate DESC
		];

		if (!workItems.isEmpty() && !testBypassPermissions && !FeatureManagement.checkPermission(PERMISO_ADMINISTRADOR)) {
			FSC_RlaApprovalAdminClient.reassignApproval(residentialLoanApplicationId, newActorId);
			update new ResidentialLoanApplication(Id = residentialLoanApplicationId, FSC_UsuarioControlDocumentos__c = newActorId);
			FSC_VisadoDesembolsoSharingService.compartirConEquipoVisado(new Set<Id>{ residentialLoanApplicationId });
			return;
		}

		for (ProcessInstanceWorkitem wi : workItems) {
			Boolean success = false;
			try {
				Approval.ProcessWorkitemRequest req = new Approval.ProcessWorkitemRequest();
				req.setWorkitemId(wi.Id);
				req.setAction('Reassign');
				req.setComments('Reasignado desde acciones.');
				req.setNextApproverIds(new List<Id>{ newActorId });
				Approval.ProcessResult result = Approval.process(req);
				success = result != null && result.isSuccess();
			} catch (Exception ex) {
				success = false;
			}
			if (!success) {
				update new ProcessInstanceWorkitem(Id = wi.Id, ActorId = newActorId);
			}
		}

		update new ResidentialLoanApplication(Id = residentialLoanApplicationId, FSC_UsuarioControlDocumentos__c = newActorId);
		FSC_VisadoDesembolsoSharingService.compartirConEquipoVisado(new Set<Id>{ residentialLoanApplicationId });
	}

	@AuraEnabled
	public static List<Map<String, String>> getUsuariosGestionPlanilla(Id residentialLoanApplicationId) {
		validarPermisoVisadoOSupervisorOAdmin();
		validarSolicitudEnSubestado(residentialLoanApplicationId, SUBESTADO_PENDIENTE_PLANILLA);
		return opcionesUsuariosColas(COLAS_GESTION_PLANILLAS);
	}

	@AuraEnabled
	public static void reasignarUsuarioGestionPlanilla(Id residentialLoanApplicationId, Id usuarioId) {
		validarPermisoVisadoOSupervisorOAdmin();
		validarSolicitudEnSubestado(residentialLoanApplicationId, SUBESTADO_PENDIENTE_PLANILLA);
		validarUsuarioEnColas(COLAS_GESTION_PLANILLAS, usuarioId, 'Gestión de planillas de desembolso');

		update new ResidentialLoanApplication(Id = residentialLoanApplicationId, FSC_UsuarioGestionPlanilla__c = usuarioId);
		FSC_VisadoDesembolsoSharingService.compartirConEquipoVisado(new Set<Id>{ residentialLoanApplicationId });
	}

	private static void validarPermisoVisadoOSupervisorOAdmin() {
		if (testBypassPermissions) {
			return;
		}
		Boolean permitido =
			FeatureManagement.checkPermission(PERMISO_DESEMBOLSO_CREDITOS) ||
			FeatureManagement.checkPermission(PERMISO_CONTROL_DOCUMENTOS) ||
			FeatureManagement.checkPermission(PERMISO_SUPERVISOR) ||
			FeatureManagement.checkPermission(PERMISO_ADMINISTRADOR);
		if (!permitido) {
			throw new AuraHandledException('Solo un usuario de visado de desembolso, Supervisor o Administrador puede reasignar esta etapa.');
		}
	}

	private static void validarSolicitudEnSubestado(Id residentialLoanApplicationId, String subestado) {
		if (residentialLoanApplicationId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}
		List<ResidentialLoanApplication> solicitudes = [
			SELECT FSC_Subestado__c
			FROM ResidentialLoanApplication
			WHERE Id = :residentialLoanApplicationId
			LIMIT 1
		];
		if (solicitudes.isEmpty() || solicitudes[0].FSC_Subestado__c != subestado) {
			throw new AuraHandledException('La solicitud no está en ' + subestado + '.');
		}
	}

	private static List<Map<String, String>> opcionesUsuariosColas(Set<String> colasDeveloperNames) {
		List<Map<String, String>> opciones = new List<Map<String, String>>();
		for (User usuario : obtenerUsuariosColas(colasDeveloperNames)) {
			opciones.add(new Map<String, String>{ 'label' => usuario.Name, 'value' => usuario.Id });
		}
		return opciones;
	}

	private static void validarUsuarioEnColas(Set<String> colasDeveloperNames, Id usuarioId, String nombreCola) {
		for (User usuario : obtenerUsuariosColas(colasDeveloperNames)) {
			if (usuario.Id == usuarioId) {
				return;
			}
		}
		throw new AuraHandledException('Seleccione un usuario activo de la cola de ' + nombreCola + '.');
	}

	private static List<User> obtenerUsuariosColas(Set<String> colasDeveloperNames) {
		List<Group> colas = [
			SELECT Id
			FROM Group
			WHERE Type = 'Queue' AND DeveloperName IN :colasDeveloperNames
		];
		if (colas.isEmpty()) {
			return new List<User>();
		}
		Set<Id> miembros = new Set<Id>();
		for (Group cola : colas) {
			miembros.addAll(FSC_RandomQueueApproverAction.collectCandidatePrincipalIds(cola.Id));
		}
		return miembros.isEmpty()
			? new List<User>()
			: [SELECT Id, Name FROM User WHERE Id IN :miembros AND IsActive = TRUE ORDER BY Name];
	}
}
