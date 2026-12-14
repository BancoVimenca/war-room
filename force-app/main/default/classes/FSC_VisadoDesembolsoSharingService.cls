public without sharing class FSC_VisadoDesembolsoSharingService {
	private static final Set<String> SUBESTADOS_VISADO = new Set<String>{
		'Documentación para desembolso y firmas',
		'Pendiente planilla de desembolso'
	};
	private static final Set<String> COLAS_VISADO = new Set<String>{
		'FSC_AprobadoresRecepcionYControlDeDocs',
		'FSC_ColaRecepcionYControlDeDocumentos',
		'FSC_GestionPlanillasDeDesembolso'
	};

	private static Set<Id> usuariosVisadoCache;

	public static void compartirSiCorresponde(List<ResidentialLoanApplication> nuevas, Map<Id, ResidentialLoanApplication> anteriores) {
		if (nuevas == null || nuevas.isEmpty()) {
			return;
		}

		Set<Id> solicitudIds = new Set<Id>();
		for (ResidentialLoanApplication rla : nuevas) {
			if (rla.Status != 'En proceso' || !SUBESTADOS_VISADO.contains(rla.FSC_Subestado__c)) {
				continue;
			}
			ResidentialLoanApplication anterior = anteriores == null ? null : anteriores.get(rla.Id);
			if (
				anterior == null ||
				anterior.Status != rla.Status ||
				anterior.FSC_Subestado__c != rla.FSC_Subestado__c ||
				anterior.FSC_UsuarioControlDocumentos__c != rla.FSC_UsuarioControlDocumentos__c ||
				anterior.FSC_UsuarioGestionPlanilla__c != rla.FSC_UsuarioGestionPlanilla__c
			) {
				solicitudIds.add(rla.Id);
			}
		}

		if (!solicitudIds.isEmpty()) {
			compartirConEquipoVisado(solicitudIds);
		}
	}

	public static void compartirConEquipoVisado(Set<Id> solicitudIds) {
		if (solicitudIds == null || solicitudIds.isEmpty()) {
			return;
		}

		Set<Id> usuariosVisado = obtenerUsuariosVisado();
		if (usuariosVisado.isEmpty()) {
			return;
		}

		Set<String> existentes = new Set<String>();
		for (ResidentialLoanApplicationShare share : [
			SELECT ParentId, UserOrGroupId
			FROM ResidentialLoanApplicationShare
			WHERE ParentId IN :solicitudIds AND UserOrGroupId IN :usuariosVisado
		]) {
			existentes.add(String.valueOf(share.ParentId) + ':' + String.valueOf(share.UserOrGroupId));
		}

		List<ResidentialLoanApplicationShare> nuevosShares = new List<ResidentialLoanApplicationShare>();
		for (Id solicitudId : solicitudIds) {
			for (Id usuarioId : usuariosVisado) {
				String clave = String.valueOf(solicitudId) + ':' + String.valueOf(usuarioId);
				if (!existentes.contains(clave)) {
					nuevosShares.add(
						new ResidentialLoanApplicationShare(
							ParentId = solicitudId,
							UserOrGroupId = usuarioId,
							AccessLevel = 'Edit',
							RowCause = 'Manual'
						)
					);
				}
			}
		}

		if (!nuevosShares.isEmpty()) {
			Database.insert(nuevosShares, false);
		}
	}

	@TestVisible
	private static Set<Id> obtenerUsuariosVisado() {
		if (usuariosVisadoCache != null) {
			return usuariosVisadoCache;
		}

		Set<Id> candidatos = new Set<Id>();
		for (Group cola : [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName IN :COLAS_VISADO]) {
			candidatos.addAll(FSC_RandomQueueApproverAction.collectCandidatePrincipalIds(cola.Id));
		}

		usuariosVisadoCache = new Set<Id>();
		if (!candidatos.isEmpty()) {
			for (User u : [SELECT Id FROM User WHERE Id IN :candidatos AND IsActive = TRUE]) {
				usuariosVisadoCache.add(u.Id);
			}
		}
		return usuariosVisadoCache;
	}
}
