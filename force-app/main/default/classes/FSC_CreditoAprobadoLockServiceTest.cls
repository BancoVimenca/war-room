@IsTest
private class FSC_CreditoAprobadoLockServiceTest {
	private static ResidentialLoanApplication createRlaAprobada() {
		Account acc = new Account(Name = 'Cuenta Lock ' + System.now().getTime(), ACC_NumIdentificacion__c = '00108803611');
		insert acc;
		ResidentialLoanApplication rla = new ResidentialLoanApplication(
			Name = 'RLA Lock ' + System.now().getTime(),
			AccountId = acc.Id,
			RecordTypeId = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
				.get('FSC_Solicitud_Credito_Consumo')
				.getRecordTypeId(),
			Status = 'En proceso',
			FSC_Subestado__c = 'An\u00E1lisis de cr\u00E9dito',
			FSC_Monto__c = 5000,
			FSC_Plazo_meses__c = '24',
			FSC_TasaInteres__c = 14,
			FSC_lineaFinanciera__c = '32',
			FSC_subAplicacion__c = '401'
		);
		insert rla;
		update new ResidentialLoanApplication(Id = rla.Id, FSC_SolicitudAprobadaPorComite__c = true);
		return rla;
	}


	private static User crearUsuarioNoAdministrador() {
		User usuario;
		System.runAs(new User(Id = UserInfo.getUserId())) {
			String clave = String.valueOf(System.currentTimeMillis());
			Profile perfilBase = [
				SELECT Id
				FROM Profile
				WHERE UserType = 'Standard' AND UserLicense.Name = 'Salesforce' AND PermissionsModifyAllData = false
				ORDER BY Name
				LIMIT 1
			];
			usuario = new User(
				Alias = 'lock' + clave.right(4),
				Email = 'lock.sol0386.' + clave + '@example.com',
				EmailEncodingKey = 'UTF-8',
				FirstName = 'Test',
				LastName = 'LockSol0386',
				CommunityNickname = 'lock' + clave,
				LanguageLocaleKey = 'es',
				LocaleSidKey = 'es_DO',
				ProfileId = perfilBase.Id,
				TimeZoneSidKey = 'America/Puerto_Rico',
				Username = 'lock.sol0386.' + clave + '@example.com.test'
			);
			Map<String, Schema.SObjectField> campos = Schema.SObjectType.User.fields.getMap();
			for (String campo : new List<String>{ 'USE_Oficina__c', 'Canal_Atencion__c' }) {
				if (!campos.containsKey(campo)) {
					continue;
				}
				for (Schema.PicklistEntry valor : campos.get(campo).getDescribe().getPicklistValues()) {
					if (valor.isActive()) {
						usuario.put(campo, valor.getValue());
						break;
					}
				}
			}
			if (campos.containsKey('USE_Codigo__c')) {
				usuario.put('USE_Codigo__c', 'TEST');
			}
			// El flow "Información usuario" busca la oficina del usuario en Datos_Maestros__c y falla si no existe.
			String oficina = campos.containsKey('USE_Oficina__c') ? (String) usuario.get('USE_Oficina__c') : null;
			if (
				!String.isBlank(oficina) &&
				[SELECT COUNT() FROM Datos_Maestros__c WHERE DM_Codigo_Oficina__c = :oficina AND DM_Tipo__c = 'Oficina'] == 0
			) {
				insert new Datos_Maestros__c(Name = 'Oficina test ' + oficina, DM_Codigo_Oficina__c = oficina, DM_Tipo__c = 'Oficina');
			}
			insert usuario;
		}
		return usuario;
	}

	@IsTest
	static void retomaSolicitudPermiteReiniciarMarcasDeAprobacion() {
		ResidentialLoanApplication rla = createRlaAprobada();

		FSC_CreditoAprobadoLockService.iniciarRetomarSolicitud();
		try {
			update new ResidentialLoanApplication(Id = rla.Id, FSC_SolicitudAprobadaPorComite__c = false, FSC_Aprobado_con_Condiciones__c = false);
		} finally {
			FSC_CreditoAprobadoLockService.finalizarRetomarSolicitud();
		}

		Assert.isFalse([SELECT FSC_SolicitudAprobadaPorComite__c FROM ResidentialLoanApplication WHERE Id = :rla.Id].FSC_SolicitudAprobadaPorComite__c);
	}

	@IsTest
	static void sinRetomaLaSolicitudAprobadaSigueBloqueadaParaNoAdministradores() {
		ResidentialLoanApplication rla = createRlaAprobada();
		Boolean esAdmin = FeatureManagement.checkPermission('FSC_CP_Administrador');

		FSC_CreditoAprobadoLockService.iniciarRetomarSolicitud();
		FSC_CreditoAprobadoLockService.finalizarRetomarSolicitud();
		Boolean bloqueado = false;
		try {
			update new ResidentialLoanApplication(Id = rla.Id, FSC_Monto__c = 9000);
		} catch (DmlException e) {
			bloqueado = e.getMessage().contains('Aprobada');
		}

		Assert.areEqual(!esAdmin, bloqueado, 'Un no administrador no puede editar campos cr\u00EDticos de una solicitud aprobada.');
	}

	private static Id fakeId(Schema.SObjectType tipo, Integer n) {
		return tipo.getDescribe().getKeyPrefix() + String.valueOf(1000 + n).leftPad(12, '0');
	}

	private static Integer errores(SObject registro) {
		return registro.getErrors().size();
	}

	@IsTest
	static void validacionesDeRegistrosHijosBloqueanSolicitudAprobada() {
		User noAdmin = crearUsuarioNoAdministrador();
		ResidentialLoanApplication rla = createRlaAprobada();
		System.runAs(noAdmin) {
			Boolean esAdmin = FeatureManagement.checkPermission('FSC_CP_Administrador');
			Integer esperado = esAdmin ? 0 : 1;

			LoanApplicant participante = new LoanApplicant(LoanApplicationId = rla.Id);
			FSC_CreditoAprobadoLockService.validarParticipantes(new List<LoanApplicant>{ participante });
			Assert.areEqual(esperado, errores(participante));

			LoanApplicationAsset activo = new LoanApplicationAsset(LoanApplicationId = rla.Id);
			FSC_CreditoAprobadoLockService.validarActivosSolicitud(new List<LoanApplicationAsset>{ activo });
			Assert.areEqual(esperado, errores(activo));

			FSC_Facilidades_De_Credito__c facilidad = new FSC_Facilidades_De_Credito__c(FSC_Residential_Loan_Application__c = rla.Id);
			FSC_CreditoAprobadoLockService.validarFacilidades(new List<FSC_Facilidades_De_Credito__c>{ facilidad });
			Assert.areEqual(esperado, errores(facilidad));

			FSC_Seguro__c seguro = new FSC_Seguro__c(FSC_Residential_Loan_Application__c = rla.Id);
			FSC_CreditoAprobadoLockService.validarSeguros(new List<FSC_Seguro__c>{ seguro });
			Assert.areEqual(esperado, errores(seguro));

			FSC_Garantia__c garantiaNueva = new FSC_Garantia__c(FSC_Residential_Loan_Application__c = rla.Id);
			FSC_CreditoAprobadoLockService.validarGarantias(new List<FSC_Garantia__c>{ garantiaNueva }, null, false);
			Assert.areEqual(esperado, errores(garantiaNueva));

			Id garantiaId = fakeId(FSC_Garantia__c.SObjectType, 1);
			FSC_Garantia__c anterior = new FSC_Garantia__c(Id = garantiaId, FSC_Residential_Loan_Application__c = rla.Id);
			FSC_Garantia__c actual = new FSC_Garantia__c(Id = garantiaId, FSC_Residential_Loan_Application__c = rla.Id, FSC_Tasado_Por__c = 'Otro');
			FSC_CreditoAprobadoLockService.validarGarantias(
				new List<FSC_Garantia__c>{ actual },
				new Map<Id, FSC_Garantia__c>{ garantiaId => anterior },
				true
			);
			Assert.areEqual(0, errores(actual), 'El tasador es un campo editable tras la aprobaci\u00F3n.');
		}
	}

	@IsTest
	static void datosDeContratoYPlanillaTienenVentanasControladas() {
		User noAdmin = crearUsuarioNoAdministrador();
		ResidentialLoanApplication rla = createRlaAprobada();
		System.runAs(noAdmin) {
			Boolean esAdmin = FeatureManagement.checkPermission('FSC_CP_Administrador');

			Id activoId = fakeId(LoanApplicationAsset.SObjectType, 1);
			LoanApplicationAsset activoAnterior = new LoanApplicationAsset(Id = activoId, LoanApplicationId = rla.Id, Name = 'Original');
			LoanApplicationAsset activoIgual = new LoanApplicationAsset(Id = activoId, LoanApplicationId = rla.Id, Name = 'Original');
			LoanApplicationAsset activoCambiado = new LoanApplicationAsset(Id = activoId, LoanApplicationId = rla.Id, Name = 'Cambiado');

			FSC_CreditoAprobadoLockService.iniciarDatosContrato();
			FSC_CreditoAprobadoLockService.validarActivosSolicitud(
				new List<LoanApplicationAsset>{ activoIgual },
				new Map<Id, LoanApplicationAsset>{ activoId => activoAnterior }
			);
			FSC_CreditoAprobadoLockService.validarActivosSolicitud(
				new List<LoanApplicationAsset>{ activoCambiado },
				new Map<Id, LoanApplicationAsset>{ activoId => activoAnterior }
			);
			FSC_Seguro__c seguroNuevo = new FSC_Seguro__c(FSC_Residential_Loan_Application__c = rla.Id);
			FSC_CreditoAprobadoLockService.validarSeguros(new List<FSC_Seguro__c>{ seguroNuevo }, null, true);
			FSC_CreditoAprobadoLockService.finalizarDatosContrato();

			Assert.areEqual(0, errores(activoIgual));
			Assert.areEqual(esAdmin ? 0 : 1, errores(activoCambiado));
			Assert.areEqual(0, errores(seguroNuevo), 'El contrato puede crear el seguro de una solicitud aprobada.');

			FSC_CreditoAprobadoLockService.iniciarPlanillaDesembolso();
						ResidentialLoanApplication anterior = new ResidentialLoanApplication(
				Id = rla.Id,
				FSC_SolicitudAprobadaPorComite__c = true,
				FSC_Monto__c = 5000
			);
			ResidentialLoanApplication vacioCompletado = new ResidentialLoanApplication(
				Id = rla.Id,
				FSC_SolicitudAprobadaPorComite__c = true,
				FSC_Monto__c = 5000,
				FSC_FormaPago__c = 'Cuota fija'
			);
			ResidentialLoanApplication montoCambiado = new ResidentialLoanApplication(
				Id = rla.Id,
				FSC_SolicitudAprobadaPorComite__c = true,
				FSC_Monto__c = 9999
			);
			FSC_CreditoAprobadoLockService.validarCamposCriticosSolicitud(
				new List<ResidentialLoanApplication>{ vacioCompletado, montoCambiado },
				new Map<Id, ResidentialLoanApplication>{ rla.Id => anterior }
			);
			FSC_CreditoAprobadoLockService.finalizarPlanillaDesembolso();

			Assert.areEqual(0, errores(vacioCompletado), 'La planilla puede completar campos cr\u00EDticos vac\u00EDos.');
			Assert.areEqual(esAdmin ? 0 : 1, errores(montoCambiado), 'La planilla nunca cambia un valor ya aprobado.');
		}
	}

	@IsTest
	static void garantiasEnDesembolsoPermitenAgregarYModificarPeroNoEliminar() {
		User noAdmin = crearUsuarioNoAdministrador();
		ResidentialLoanApplication rla = createRlaAprobada();
		update new ResidentialLoanApplication(Id = rla.Id, FSC_Subestado__c = 'Desembolso');

		System.runAs(noAdmin) {
			Boolean esAdmin = FeatureManagement.checkPermission('FSC_CP_Administrador');

			FSC_Garantia__c garantiaNueva = new FSC_Garantia__c(
				FSC_Residential_Loan_Application__c = rla.Id,
				FSC_Descripcion_de_la_Garantia__c = 'Garantía agregada en desembolso'
			);
			FSC_CreditoAprobadoLockService.validarGarantias(new List<FSC_Garantia__c>{ garantiaNueva }, null, false, false);
			Assert.areEqual(0, errores(garantiaNueva), 'En Desembolso debe permitirse agregar garantías.');

			Id garantiaId = fakeId(FSC_Garantia__c.SObjectType, 2);
			FSC_Garantia__c anterior = new FSC_Garantia__c(
				Id = garantiaId,
				FSC_Residential_Loan_Application__c = rla.Id,
				FSC_Descripcion_de_la_Garantia__c = 'Original'
			);
			FSC_Garantia__c actual = new FSC_Garantia__c(
				Id = garantiaId,
				FSC_Residential_Loan_Application__c = rla.Id,
				FSC_Descripcion_de_la_Garantia__c = 'Modificada en desembolso'
			);
			FSC_CreditoAprobadoLockService.validarGarantias(
				new List<FSC_Garantia__c>{ actual },
				new Map<Id, FSC_Garantia__c>{ garantiaId => anterior },
				true,
				false
			);
			Assert.areEqual(0, errores(actual), 'En Desembolso debe permitirse modificar garantías.');

			FSC_Garantia__c actualModalidad = new FSC_Garantia__c(
				Id = garantiaId,
				FSC_Residential_Loan_Application__c = rla.Id,
				FSC_ModalidadFormalizacion__c = 'Registro antes del desembolso'
			);
			FSC_CreditoAprobadoLockService.validarGarantias(
				new List<FSC_Garantia__c>{ actualModalidad },
				new Map<Id, FSC_Garantia__c>{ garantiaId => anterior },
				true
			);
			Assert.areEqual(0, errores(actualModalidad), 'La modalidad de formalizaci\u00F3n debe ser editable tras la aprobaci\u00F3n.');

			FSC_Garantia__c garantiaEliminada = new FSC_Garantia__c(
				Id = garantiaId,
				FSC_Residential_Loan_Application__c = rla.Id
			);
			FSC_CreditoAprobadoLockService.validarGarantias(new List<FSC_Garantia__c>{ garantiaEliminada }, null, false, true);
			Assert.areEqual(esAdmin ? 0 : 1, errores(garantiaEliminada), 'En Desembolso debe mantenerse bloqueada la eliminación.');
		}
	}

	@IsTest
	static void procesoPostAprobacionPermiteEdicionControlada() {
		User noAdmin = crearUsuarioNoAdministrador();
		ResidentialLoanApplication rla = createRlaAprobada();
		System.runAs(noAdmin) {
			FSC_CreditoAprobadoLockService.iniciarProcesoPostAprobacion();
			LoanApplicant participante = new LoanApplicant(LoanApplicationId = rla.Id);
			FSC_CreditoAprobadoLockService.validarParticipantes(new List<LoanApplicant>{ participante });
			Assert.areEqual(0, errores(participante));
			FSC_CreditoAprobadoLockService.finalizarProcesoPostAprobacion();
		}
	}
}