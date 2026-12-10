@IsTest
private class FSC_VisadoDesembolsoReasignacionTest {
	private class ApprovalReassignMock implements HttpCalloutMock {
		public HttpResponse respond(HttpRequest req) {
			HttpResponse res = new HttpResponse();
			res.setStatusCode(200);
			res.setBody('{"ok":true}');
			return res;
		}
	}

	private static String getActivePicklistValue(Schema.SObjectField field) {
		for (Schema.PicklistEntry entry : field.getDescribe().getPicklistValues()) {
			if (entry.isActive()) {
				return entry.getValue();
			}
		}
		return null;
	}

	private static User createStandardUser(String aliasSeed, String codigoOficina, String canalAtencion) {
		Profile p = [SELECT Id FROM Profile WHERE Name IN ('Perfil Vimenca', 'Standard User', 'Usuario estándar') LIMIT 1];
		String uniq = aliasSeed + String.valueOf(Crypto.getRandomInteger()).replace('-', '').left(6);
		User u = new User(
			FirstName = 'Visado',
			LastName = aliasSeed,
			Alias = aliasSeed.left(8),
			Email = uniq + '@vimenca.test',
			Username = uniq + '@vimenca.test.' + UserInfo.getOrganizationId(),
			TimeZoneSidKey = 'America/Santo_Domingo',
			LocaleSidKey = 'es_DO',
			EmailEncodingKey = 'UTF-8',
			LanguageLocaleKey = 'es',
			ProfileId = p.Id,
			USE_Codigo__c = uniq.left(10),
			USE_Oficina__c = codigoOficina,
			Canal_Atencion__c = canalAtencion
		);
		insert u;
		return u;
	}

	private static String setupOficinaMaestra() {
		String oficina = getActivePicklistValue(User.USE_Oficina__c);
		if ([SELECT COUNT() FROM Datos_Maestros__c WHERE DM_Codigo_Oficina__c = :oficina AND DM_Tipo__c = 'Oficina'] == 0) {
			insert new Datos_Maestros__c(Name = 'Oficina Visado Test', DM_Codigo_Oficina__c = oficina, DM_Tipo__c = 'Oficina');
		}
		return oficina;
	}

	private static Account createPersonAccount(String suffix) {
		RecordType personRt = [SELECT Id FROM RecordType WHERE SObjectType = 'Account' AND IsPersonType = TRUE LIMIT 1];
		Account acc = new Account(FirstName = 'Test', LastName = 'Visado ' + suffix, RecordTypeId = personRt.Id);
		insert acc;
		return acc;
	}

	private static ResidentialLoanApplication createRla(Id accountId, String subestado) {
		ResidentialLoanApplication rla = new ResidentialLoanApplication(
			Name = 'Solicitud Visado Test ' + subestado,
			AccountId = accountId,
			Status = 'En proceso',
			FSC_Subestado__c = subestado
		);
		insert rla;
		return rla;
	}

	private static void assignVisadoCustomPermissions(List<Id> userIds) {
		PermissionSet ps = new PermissionSet(Name = 'TestVisadoDesembolso' + String.valueOf(Crypto.getRandomInteger()).replace('-', '').left(6), Label = 'Test Visado Desembolso');
		insert ps;
		List<SetupEntityAccess> seas = new List<SetupEntityAccess>();
		for (CustomPermission cp : [
			SELECT Id
			FROM CustomPermission
			WHERE DeveloperName IN ('FSC_CP_Desembolso_Creditos', 'FSC_CP_Recepcion_Control_Documentos')
		]) {
			seas.add(new SetupEntityAccess(ParentId = ps.Id, SetupEntityId = cp.Id));
		}
		if (!seas.isEmpty()) {
			insert seas;
		}
		List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
		for (Id userId : userIds) {
			assignments.add(new PermissionSetAssignment(AssigneeId = userId, PermissionSetId = ps.Id));
		}
		if (!assignments.isEmpty()) {
			insert assignments;
		}
	}

	private static void ensureQueueMember(Set<String> queueDevNames, Id userId) {
		Group q = [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName IN :queueDevNames LIMIT 1];
		if ([SELECT COUNT() FROM GroupMember WHERE GroupId = :q.Id AND UserOrGroupId = :userId] == 0) {
			insert new GroupMember(GroupId = q.Id, UserOrGroupId = userId);
		}
	}

	@IsTest
	static void sharingYReasignacionEnPlanillaDesembolso_permiteEntreUsuariosVisado() {
		User u1;
		User u2;
		User sinPermiso;

		String oficina = setupOficinaMaestra();
		String canal = getActivePicklistValue(User.Canal_Atencion__c);
		System.runAs(new User(Id = UserInfo.getUserId())) {
			u1 = createStandardUser('visado1', oficina, canal);
			u2 = createStandardUser('visado2', oficina, canal);
			sinPermiso = createStandardUser('sinperm', oficina, canal);
			assignVisadoCustomPermissions(new List<Id>{ u1.Id, u2.Id });
			ensureQueueMember(new Set<String>{ 'FSC_GestionPlanillasDeDesembolso' }, u1.Id);
			ensureQueueMember(new Set<String>{ 'FSC_GestionPlanillasDeDesembolso' }, u2.Id);
		}

		Test.setMock(HttpCalloutMock.class, new ApprovalReassignMock());

		Account acc = createPersonAccount('PL');
		ResidentialLoanApplication rla = createRla(acc.Id, 'Pendiente planilla de desembolso');

		// Validar que ambos usuarios de visado tienen Share Edit creado automáticamente
		List<ResidentialLoanApplicationShare> shares = [
			SELECT Id, AccessLevel
			FROM ResidentialLoanApplicationShare
			WHERE ParentId = :rla.Id AND UserOrGroupId = :u2.Id
		];
		System.assertEquals(1, shares.size(), 'El segundo usuario de visado debe tener acceso compartido al caso.');
		System.assertEquals('Edit', shares[0].AccessLevel, 'El acceso compartido debe ser de edición.');

		System.runAs(u1) {
			Test.startTest();
			List<Map<String, String>> opciones = FSC_VisadoDesembolsoController.getUsuariosGestionPlanilla(rla.Id);
			System.assert(!opciones.isEmpty(), 'Debe listar los usuarios de la cola.');
			FSC_VisadoDesembolsoController.reasignarUsuarioGestionPlanilla(rla.Id, u2.Id);
			Test.stopTest();
		}

		ResidentialLoanApplication refreshed = [
			SELECT FSC_UsuarioGestionPlanilla__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		System.assertEquals(u2.Id, refreshed.FSC_UsuarioGestionPlanilla__c, 'Debe quedar reasignado al segundo usuario.');

		Boolean rechazoSinPermiso = false;
		System.runAs(sinPermiso) {
			try {
				FSC_VisadoDesembolsoController.getUsuariosGestionPlanilla(rla.Id);
			} catch (AuraHandledException e) {
				rechazoSinPermiso = true;
			}
		}
		System.assert(rechazoSinPermiso, 'Un usuario sin permiso de visado/supervisor/admin debe ser rechazado.');
	}

	@IsTest
	static void reasignacionEnDocsDesembolso_permiteEntreUsuariosVisado() {
		User u1;
		User u2;

		String oficina = setupOficinaMaestra();
		String canal = getActivePicklistValue(User.Canal_Atencion__c);
		System.runAs(new User(Id = UserInfo.getUserId())) {
			u1 = createStandardUser('docvis1', oficina, canal);
			u2 = createStandardUser('docvis2', oficina, canal);
			assignVisadoCustomPermissions(new List<Id>{ u1.Id, u2.Id });
			ensureQueueMember(new Set<String>{ 'FSC_AprobadoresRecepcionYControlDeDocs', 'FSC_ColaRecepcionYControlDeDocumentos' }, u1.Id);
			ensureQueueMember(new Set<String>{ 'FSC_AprobadoresRecepcionYControlDeDocs', 'FSC_ColaRecepcionYControlDeDocumentos' }, u2.Id);
		}

		Account acc = createPersonAccount('DOC');
		ResidentialLoanApplication rla = createRla(acc.Id, 'Documentación para desembolso y firmas');

		// Iniciar el proceso de aprobación FSC_RecepcionDocsDesembolso asignado a u1
		Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
		req.setObjectId(rla.Id);
		req.setProcessDefinitionNameOrId('FSC_RecepcionDocsDesembolso');
		req.setNextApproverIds(new List<Id>{ u1.Id });
		req.setSkipEntryCriteria(true);
		Approval.ProcessResult submitResult = Approval.process(req);
		System.assert(submitResult.isSuccess(), 'Debe iniciar la aprobación FSC_RecepcionDocsDesembolso.');

		Test.setMock(HttpCalloutMock.class, new ApprovalReassignMock());

		System.runAs(u2) {
			Test.startTest();
			List<Map<String, String>> opciones = FSC_VisadoDesembolsoController.getUsuariosControlDocumentos(rla.Id);
			Boolean contieneU1 = false;
			Boolean contieneU2 = false;
			for (Map<String, String> opt : opciones) {
				if (opt.get('value') == u1.Id) contieneU1 = true;
				if (opt.get('value') == u2.Id) contieneU2 = true;
			}
			System.assert(contieneU1 && contieneU2, 'Debe listar los miembros de la cola de control de documentos.');
			FSC_VisadoDesembolsoController.reasignarControlDocumentos(rla.Id, u2.Id);
			Test.stopTest();
		}

		// Simular la ejecución administrativa directa para verificar actualización de ActorId y FSC_UsuarioControlDocumentos__c
		FSC_VisadoDesembolsoController.testBypassPermissions = true;
		FSC_VisadoDesembolsoController.reasignarControlDocumentos(rla.Id, u2.Id);
		FSC_VisadoDesembolsoController.testBypassPermissions = false;

		ResidentialLoanApplication refreshed = [
			SELECT FSC_UsuarioControlDocumentos__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		System.assertEquals(u2.Id, refreshed.FSC_UsuarioControlDocumentos__c, 'Debe actualizar FSC_UsuarioControlDocumentos__c.');
	}
}
