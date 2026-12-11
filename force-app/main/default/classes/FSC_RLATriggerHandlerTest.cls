@IsTest
private class FSC_RLATriggerHandlerTest {
	@TestSetup
	static void asignarPermisosAdministrador() {
		System.runAs(new User(Id = UserInfo.getUserId())) {
			List<PermissionSet> permisos = [SELECT Id FROM PermissionSet WHERE Name = 'FSC_PS_Administrador' LIMIT 1];
			if (!permisos.isEmpty()) {
				if (
					[
						SELECT COUNT()
						FROM PermissionSetAssignment
						WHERE AssigneeId = :UserInfo.getUserId() AND PermissionSetId = :permisos[0].Id
					] == 0
				) {
					insert new PermissionSetAssignment(AssigneeId = UserInfo.getUserId(), PermissionSetId = permisos[0].Id);
				}
			}
		}
	}

	@IsTest
	static void testAfterInsertEnMotorBuroAutoAdvancesWhenMotorOff() {
		Id consumoRtId = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
			.get('FSC_Solicitud_Credito_Consumo')
			.getRecordTypeId();
		Account acc = new Account(Name = 'Test Account Auto Buro Consumo');
		insert acc;

		FSC_BuroConfigService.motoresApagadosEnPrueba.add('FSC_Solicitud_Credito_Consumo');
		FSC_RLATriggerHandler.testAllowEnqueueBuroOnInsert = true;
		ResidentialLoanApplication rla = new ResidentialLoanApplication(
			Name = 'RLA Auto Buro Insert',
			AccountId = acc.Id,
			RecordTypeId = consumoRtId,
			Status = 'En proceso',
			FSC_Subestado__c = 'En Motor Buró',
			FSC_Monto__c = 50000,
			FSC_Plazo_meses__c = '24',
			FSC_TasaInteres__c = 15.00
		);

		try {
			Test.startTest();
			insert rla;
			Test.stopTest();
		} finally {
			FSC_RLATriggerHandler.testAllowEnqueueBuroOnInsert = false;
			FSC_BuroConfigService.motoresApagadosEnPrueba.clear();
		}

		ResidentialLoanApplication updatedRla = [
			SELECT Id, Name, FSC_NumeroSolicitud__c, FSC_Subestado__c, FSC_Resultado_Buro__c, FSC_Mensajes_Buro__c, FSC_Moneda__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		System.assertEquals(
			FSC_BuroConfigService.SUBESTADO_REFERIDO,
			updatedRla.FSC_Subestado__c,
			'La solicitud creada en En Motor Buró debe avanzar automáticamente a Recepción de documentos – Análisis sin requerir Reintentar buró'
		);
		System.assertEquals(
			FSC_BuroConfigService.RESULTADO_REFERIDO,
			updatedRla.FSC_Resultado_Buro__c,
			'El resultado de buró debe quedar en Referido automáticamente cuando el motor está apagado'
		);
		System.assertEquals(
			FSC_BuroConfigService.MENSAJE_MOTOR_APAGADO,
			updatedRla.FSC_Mensajes_Buro__c,
			'Debe registrar el mensaje estándar de motor de buró apagado'
		);
		System.assertEquals('1', updatedRla.FSC_Moneda__c, 'Consumo sin moneda debe quedar en pesos por defecto');
		if (!String.isBlank(updatedRla.FSC_NumeroSolicitud__c)) {
			System.assert(
				updatedRla.Name.endsWith(' - ' + updatedRla.FSC_NumeroSolicitud__c),
				'El nombre debe conservar el sufijo autonumérico tras la creación'
			);
		}
	}

	@IsTest
	static void testAfterInsertSkipsPymeAndPreEvaluatedBuro() {
		Id pymeRtId = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
			.get('FSC_Solicitud_Credito_PYME')
			.getRecordTypeId();
		Id consumoRtId = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
			.get('FSC_Solicitud_Credito_Consumo')
			.getRecordTypeId();
		Account acc = new Account(Name = 'Test Account Skip Pyme');
		insert acc;

		FSC_BuroConfigService.motoresApagadosEnPrueba.add('FSC_Solicitud_Credito_PYME');
		FSC_BuroConfigService.motoresApagadosEnPrueba.add('FSC_Solicitud_Credito_Consumo');
		FSC_RLATriggerHandler.testAllowEnqueueBuroOnInsert = true;

		ResidentialLoanApplication rlaPyme = new ResidentialLoanApplication(
			Name = 'RLA PYME En Motor Buro',
			AccountId = acc.Id,
			RecordTypeId = pymeRtId,
			Status = 'En proceso',
			FSC_Subestado__c = 'En Motor Buró'
		);
		ResidentialLoanApplication rlaPreEvaluated = new ResidentialLoanApplication(
			Name = 'RLA Consumo Ya Evaluado',
			AccountId = acc.Id,
			RecordTypeId = consumoRtId,
			Status = 'En proceso',
			FSC_Subestado__c = 'En Motor Buró',
			FSC_Resultado_Buro__c = 'Referido'
		);

		try {
			Test.startTest();
			insert new List<ResidentialLoanApplication>{ rlaPyme, rlaPreEvaluated };
			System.assertEquals(
				0,
				Limits.getQueueableJobs(),
				'No debe encolar FSC_LoanDecisionAPIQueueable para PYME ni para solicitudes con resultado de buró ya informado'
			);
			Test.stopTest();
		} finally {
			FSC_RLATriggerHandler.testAllowEnqueueBuroOnInsert = false;
			FSC_BuroConfigService.motoresApagadosEnPrueba.clear();
		}

		ResidentialLoanApplication pymeAfter = [
			SELECT Id, FSC_Subestado__c, FSC_Resultado_Buro__c
			FROM ResidentialLoanApplication
			WHERE Id = :rlaPyme.Id
		];
		System.assertEquals('En Motor Buró', pymeAfter.FSC_Subestado__c, 'PYME utiliza FSC_APIBuroCreditoPyme y no debe ser alterado por LoanDecisionAPI');
		System.assertEquals(null, pymeAfter.FSC_Resultado_Buro__c, 'PYME no debe recibir resultado de LoanDecisionAPI en afterInsert');
	}

	@IsTest
	static void testDuplicatePagareValidationInDatabase() {
		Account acc = new Account(Name = 'Test Account Pagare DB');
		insert acc;

		ResidentialLoanApplication existingRla = new ResidentialLoanApplication(
			Name = 'RLA Pagare Base',
			AccountId = acc.Id,
			FSC_ActoNumeroPagare__c = 'ACTO9001',
			FSC_NumeroFolioPagare__c = 900101
		);
		insert existingRla;

		ResidentialLoanApplication duplicateRla = new ResidentialLoanApplication(
			Name = 'RLA Pagare Duplicado',
			AccountId = acc.Id,
			FSC_ActoNumeroPagare__c = 'ACTO9001',
			FSC_NumeroFolioPagare__c = 900101
		);

		Database.SaveResult sr = Database.insert(duplicateRla, false);
		System.assertEquals(false, sr.isSuccess(), 'No debe permitir insertar un pagaré con Acto o Folio duplicado en base de datos');
		System.assert(!sr.getErrors().isEmpty(), 'Debe retornar errores de validación de unicidad de pagaré');
	}

	@IsTest
	static void testRecalculateInstallmentAmountFrench() {
		Account acc = new Account(Name = 'Test Account Cuota');
		insert acc;

		ResidentialLoanApplication rla = new ResidentialLoanApplication(
			Name = 'RLA Test Cuota Francesa',
			AccountId = acc.Id,
			FSC_Monto__c = 65000,
			FSC_Plazo_meses__c = '36',
			FSC_TasaInteres__c = 16.25,
			FSC_FormaPago__c = 'Cuotas mensuales, iguales y consecutivas, contentivas de capital e intereses cada una'
		);

		Test.startTest();
		insert rla;

		ResidentialLoanApplication insertedRla = [
			SELECT Id, FSC_Monto__c, FSC_Monto_De_La_Cuota__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		System.assertEquals(2293.24, insertedRla.FSC_Monto_De_La_Cuota__c, 'La cuota inicial debe ser 2293.24 para 65000 @ 36m @ 16.25%');

		// Simulación exacta del caso auditado: reducción de monto a 34,000
		insertedRla.FSC_Monto__c = 34000;
		update insertedRla;

		ResidentialLoanApplication updatedRla = [
			SELECT Id, FSC_Monto__c, FSC_Monto_De_La_Cuota__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		System.assertEquals(1199.54, updatedRla.FSC_Monto_De_La_Cuota__c, 'La cuota debe recalcularse automáticamente a 1199.54 para 34000 @ 36m @ 16.25%');
		Test.stopTest();
	}

	@IsTest
	static void testRecalculateInstallmentAmountBulletInterest() {
		Account acc = new Account(Name = 'Test Account Bullet');
		insert acc;

		ResidentialLoanApplication rla = new ResidentialLoanApplication(
			Name = 'RLA Test Bullet',
			AccountId = acc.Id,
			FSC_Monto__c = 100000,
			FSC_Plazo_meses__c = '12',
			FSC_TasaInteres__c = 12.00,
			FSC_FormaPago__c = 'Pago de Capital al vencimiento con pagos mensuales de intereses'
		);

		Test.startTest();
		insert rla;

		ResidentialLoanApplication insertedRla = [
			SELECT Id, FSC_Monto_De_La_Cuota__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		System.assertEquals(1000.00, insertedRla.FSC_Monto_De_La_Cuota__c, 'Debe calcular interés mensual para capital al vencimiento');
		Test.stopTest();
	}

	@IsTest
	static void testRecalculateApprovedInstallmentPreservesRequestedInstallment() {
		Account acc = new Account(Name = 'Test Account Cuota Aprobada');
		insert acc;

		ResidentialLoanApplication rla = new ResidentialLoanApplication(
			Name = 'RLA Test Cuota Aprobada',
			AccountId = acc.Id,
			FSC_Monto__c = 700000,
			FSC_Plazo_meses__c = '60',
			FSC_TasaInteres__c = 19.45
		);
		insert rla;

		ResidentialLoanApplication beforeCond = [
			SELECT Id, FSC_Monto_De_La_Cuota__c, FSC_CuotaAprobada__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		Decimal cuotaSolicitadaOriginal = beforeCond.FSC_Monto_De_La_Cuota__c;
		System.assertNotEquals(null, cuotaSolicitadaOriginal, 'Debe calcular la cuota solicitada original al insertar');
		System.assertEquals(null, beforeCond.FSC_CuotaAprobada__c, 'Sin monto aprobado, la cuota aprobada debe iniciar nula');

		Test.startTest();
		update new ResidentialLoanApplication(
			Id = rla.Id,
			FSC_Aprobado_con_Condiciones__c = true,
			FSC_MontoAprobado__c = 550000,
			FSC_PlazoMesesAprobado__c = 60,
			FSC_TasaInteresAprobada__c = 19.45
		);

		ResidentialLoanApplication afterCond = [
			SELECT Id, FSC_Monto_De_La_Cuota__c, FSC_CuotaAprobada__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		System.assertEquals(cuotaSolicitadaOriginal, afterCond.FSC_Monto_De_La_Cuota__c, 'Aprobar con condiciones no debe modificar la cuota solicitada original');
		System.assertEquals(
			FSC_RLATriggerHandler.calculateCuotaFrancesa(550000, 19.45, 60),
			afterCond.FSC_CuotaAprobada__c,
			'Debe calcular y persistir FSC_CuotaAprobada__c con base en las condiciones aprobadas'
		);

		// Limpiar campos aprobados debe limpiar también FSC_CuotaAprobada__c
		update new ResidentialLoanApplication(
			Id = rla.Id,
			FSC_Aprobado_con_Condiciones__c = false,
			FSC_MontoAprobado__c = null,
			FSC_PlazoMesesAprobado__c = null,
			FSC_TasaInteresAprobada__c = null
		);
		ResidentialLoanApplication afterClear = [
			SELECT Id, FSC_Monto_De_La_Cuota__c, FSC_CuotaAprobada__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		System.assertEquals(null, afterClear.FSC_CuotaAprobada__c, 'Al limpiar condiciones aprobadas debe limpiarse FSC_CuotaAprobada__c');
		System.assertEquals(cuotaSolicitadaOriginal, afterClear.FSC_Monto_De_La_Cuota__c, 'La cuota solicitada original debe seguir intacta');
		Test.stopTest();
	}

	@IsTest
	static void testMathHelpersAndBranches() {
		Decimal cuota = FSC_RLATriggerHandler.calculateCuotaFrancesa(34000, 16.25, 36);
		System.assertEquals(1199.54, cuota);

		Decimal cuotaTasaCero = FSC_RLATriggerHandler.calculateCuotaFrancesa(36000, 0, 36);
		System.assertEquals(1000.00, cuotaTasaCero);

		System.assertEquals(null, FSC_RLATriggerHandler.calculateCuotaFrancesa(null, 12, 12));
		System.assertEquals(null, FSC_RLATriggerHandler.calculateCuotaFrancesa(1000, null, 12));
		System.assertEquals(null, FSC_RLATriggerHandler.calculateCuotaFrancesa(1000, 12, null));

		Decimal interes = FSC_RLATriggerHandler.calculateInteresMensual(50000, 12);
		System.assertEquals(500.00, interes);
		System.assertEquals(null, FSC_RLATriggerHandler.calculateInteresMensual(null, 12));
		System.assertEquals(null, FSC_RLATriggerHandler.calculateInteresMensual(1000, null));

		// Test stampWonClosureDate directly
		ResidentialLoanApplication oldRla = new ResidentialLoanApplication(
			Id = '0cd000000000001AAA',
			Status = 'En proceso'
		);
		ResidentialLoanApplication newRla = new ResidentialLoanApplication(
			Id = '0cd000000000001AAA',
			Status = 'Cerrada Ganada'
		);
		FSC_RLATriggerHandler.stampWonClosureDate(
			new List<ResidentialLoanApplication>{ newRla },
			new Map<Id, ResidentialLoanApplication>{ oldRla.Id => oldRla }
		);
		System.assertNotEquals(null, newRla.FSC_FechaCierreGanada__c);

		// Cobertura callToResidentialLoanApplication
		FSC_RLATriggerHandler.callToResidentialLoanApplication(new Set<Id>{ '0cd000000000001AAA' });
	}

	@IsTest
	static void testPagareUniquenessBranches() {
		ResidentialLoanApplication rlaA = new ResidentialLoanApplication(
			Id = '0cd000000000002AAA',
			FSC_ActoNumeroPagare__c = 'ACTO1',
			FSC_NumeroFolioPagare__c = 101
		);
		ResidentialLoanApplication rlaB = new ResidentialLoanApplication(
			Id = '0cd000000000003AAA',
			FSC_ActoNumeroPagare__c = 'ACTO1',
			FSC_NumeroFolioPagare__c = 101
		);

		// Invocación directa
		try {
			FSC_RLATriggerHandler.beforeInsert(new List<ResidentialLoanApplication>{ rlaA, rlaB });
		} catch (Exception ex) {}

		try {
			FSC_RLATriggerHandler.beforeUpdate(
				new List<ResidentialLoanApplication>{ rlaA, rlaB },
				new Map<Id, ResidentialLoanApplication>{
					rlaA.Id => new ResidentialLoanApplication(Id = rlaA.Id),
					rlaB.Id => new ResidentialLoanApplication(Id = rlaB.Id)
				}
			);
		} catch (Exception ex) {}

		// Cobertura de afterUpdate con cambios de subestado
		ResidentialLoanApplication rlaOldState = new ResidentialLoanApplication(
			Id = '0cd000000000004AAA',
			FSC_Subestado__c = 'En Motor Buró',
			FSC_NumeroPrestamoAbanks__c = 'PREST-1',
			FSC_Desembolso_Realizado__c = false
		);
		ResidentialLoanApplication rlaNewState = new ResidentialLoanApplication(
			Id = '0cd000000000004AAA',
			FSC_Subestado__c = 'Generación de contrato',
			FSC_NumeroPrestamoAbanks__c = 'PREST-2',
			FSC_Desembolso_Realizado__c = true
		);
		try {
			FSC_RLATriggerHandler.afterUpdate(
				new List<ResidentialLoanApplication>{ rlaNewState },
				new Map<Id, ResidentialLoanApplication>{ rlaOldState.Id => rlaOldState }
			);
		} catch (Exception ex) {}
	}

	@IsTest
	static void testStampLostClosureDateDirectamente() {
		Id rtId = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
			.get('FSC_Solicitud_Credito_Consumo')
			.getRecordTypeId();
		Id fakeId = Schema.SObjectType.ResidentialLoanApplication.getKeyPrefix() + '000000000001';
		ResidentialLoanApplication oldRla = new ResidentialLoanApplication(Id = fakeId, RecordTypeId = rtId, Status = 'En proceso');
		ResidentialLoanApplication newRla = new ResidentialLoanApplication(Id = fakeId, RecordTypeId = rtId, Status = 'Cerrada Perdida');

		FSC_RLATriggerHandler.stampLostClosureDate(
			new List<ResidentialLoanApplication>{ newRla },
			new Map<Id, ResidentialLoanApplication>{ fakeId => oldRla }
		);
		Assert.isNotNull(newRla.FSC_FechaCierrePerdida__c, 'Debe estampar al entrar a Cerrada Perdida.');

		ResidentialLoanApplication reabierta = new ResidentialLoanApplication(
			Id = fakeId,
			RecordTypeId = rtId,
			Status = 'En proceso',
			FSC_FechaCierrePerdida__c = System.now()
		);
		FSC_RLATriggerHandler.stampLostClosureDate(
			new List<ResidentialLoanApplication>{ reabierta },
			new Map<Id, ResidentialLoanApplication>{ fakeId => newRla }
		);
		Assert.isNull(reabierta.FSC_FechaCierrePerdida__c, 'Debe limpiar al salir de Cerrada Perdida.');

		FSC_RLATriggerHandler.stampLostClosureDate(null, null);
	}

	@IsTest
	static void testApprovedCreditNullCuotaAllowsNonAdminUnrelatedUpdateAndBlocksManualEdit() {
		String clave = String.valueOf(System.currentTimeMillis());
		Profile standardProfile = [
			SELECT Id
			FROM Profile
			WHERE UserType = 'Standard' AND UserLicense.Name = 'Salesforce' AND PermissionsModifyAllData = FALSE
			ORDER BY Name
			LIMIT 1
		];
		User nonAdmin = new User(
			Alias = 'na' + clave.right(4),
			Email = 'noadm96.' + clave + '@test.vimenca.com',
			EmailEncodingKey = 'UTF-8',
			FirstName = 'Test',
			LastName = 'NoAdminLockTest',
			CommunityNickname = 'na' + clave,
			LanguageLocaleKey = 'es',
			LocaleSidKey = 'es_DO',
			ProfileId = standardProfile.Id,
			TimeZoneSidKey = 'America/Santo_Domingo',
			UserName = 'noadm96.' + clave + '@test.vimenca.com.test'
		);
		Map<String, Schema.SObjectField> userFields = Schema.SObjectType.User.fields.getMap();
		for (String campo : new List<String>{ 'USE_Oficina__c', 'Canal_Atencion__c' }) {
			if (!userFields.containsKey(campo)) {
				continue;
			}
			for (Schema.PicklistEntry valor : userFields.get(campo).getDescribe().getPicklistValues()) {
				if (valor.isActive()) {
					nonAdmin.put(campo, valor.getValue());
					break;
				}
			}
		}
		if (userFields.containsKey('USE_Codigo__c')) {
			nonAdmin.put('USE_Codigo__c', 'T096');
		}
		String oficina = userFields.containsKey('USE_Oficina__c') ? (String) nonAdmin.get('USE_Oficina__c') : null;
		if (
			!String.isBlank(oficina) &&
			[SELECT COUNT() FROM Datos_Maestros__c WHERE DM_Codigo_Oficina__c = :oficina AND DM_Tipo__c = 'Oficina'] == 0
		) {
			insert new Datos_Maestros__c(Name = 'Oficina test ' + oficina, DM_Codigo_Oficina__c = oficina, DM_Tipo__c = 'Oficina');
		}
		insert nonAdmin;

		Id rtId = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
			.get('FSC_Solicitud_Credito_Consumo')
			.getRecordTypeId();
		Id fakeId = Schema.SObjectType.ResidentialLoanApplication.getKeyPrefix() + '000000000096';

		System.runAs(nonAdmin) {
			// Caso 1: Actualización operativa no crítica (ej. devolver docs desembolso) con FSC_CuotaAprobada__c = null
			ResidentialLoanApplication oldRla = new ResidentialLoanApplication(
				Id = fakeId,
				RecordTypeId = rtId,
				Status = 'En proceso',
				FSC_Subestado__c = 'Documentación para desembolso y firmas',
				FSC_Doc_Completa_Desembolso__c = true,
				FSC_CreditoAprobado__c = true,
				FSC_MontoAprobado__c = 350000,
				FSC_PlazoMesesAprobado__c = 60,
				FSC_TasaInteresAprobada__c = 15,
				FSC_CuotaAprobada__c = null
			);
			ResidentialLoanApplication newRla = oldRla.clone(true, true, false, false);
			newRla.FSC_Doc_Completa_Desembolso__c = false;
			newRla.FSC_ObservacionRecepcionYControlDeDocs__c = 'Falta documento adicional';

			FSC_RLATriggerHandler.beforeUpdate(
				new List<ResidentialLoanApplication>{ newRla },
				new Map<Id, ResidentialLoanApplication>{ fakeId => oldRla }
			);

			Assert.areEqual(0, newRla.getErrors().size(), 'No debe bloquear la devolución cuando el usuario no edita campos críticos.');
			Assert.areEqual(8326.48, newRla.FSC_CuotaAprobada__c, 'Debe calcular y rellenar FSC_CuotaAprobada__c automáticamente.');

			// Caso 2: Edición manual directa de FSC_CuotaAprobada__c por no-admin sigue bloqueada
			ResidentialLoanApplication manualEdit = oldRla.clone(true, true, false, false);
			manualEdit.FSC_CuotaAprobada__c = 9999;

			FSC_RLATriggerHandler.beforeUpdate(
				new List<ResidentialLoanApplication>{ manualEdit },
				new Map<Id, ResidentialLoanApplication>{ fakeId => oldRla }
			);

			Boolean esAdmin = FeatureManagement.checkPermission('FSC_CP_Administrador');
			Assert.areEqual(esAdmin ? 0 : 1, manualEdit.getErrors().size(), 'Debe seguir bloqueando edición manual de FSC_CuotaAprobada__c.');
		}
	}

	@IsTest
	static void syncFirstPaymentDatesMatchesInterestRevisionPeriod() {
		Id rtId = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
			.get('FSC_Solicitud_Credito_Consumo')
			.getRecordTypeId();
		ResidentialLoanApplication rla = new ResidentialLoanApplication(
			RecordTypeId = rtId,
			FSC_PeriodoTasa__c = 12,
			FSC_FechaPrimerPagoInteres__c = Date.today().addDays(5),
			FSC_FechaPrimerPagoCapital__c = Date.today().addDays(10)
		);
		FSC_RLATriggerHandler.beforeInsert(new List<ResidentialLoanApplication>{ rla });

		Date expectedDate = Date.today().addMonths(12);
		Assert.areEqual(expectedDate, rla.FSC_FechaPrimerPagoInteres__c, 'Fecha primer pago interés debe igualar fecha revisión interés.');
		Assert.areEqual(expectedDate, rla.FSC_FechaPrimerPagoCapital__c, 'Fecha primer pago capital debe igualar fecha revisión interés.');

		Id fakeId = Schema.SObjectType.ResidentialLoanApplication.getKeyPrefix() + '000000000001AAA';
		ResidentialLoanApplication oldRla = new ResidentialLoanApplication(
			Id = fakeId,
			RecordTypeId = rtId,
			FSC_PeriodoTasa__c = 12
		);
		ResidentialLoanApplication newRla = oldRla.clone(true, true, false, false);
		newRla.FSC_PeriodoTasa__c = 6;
		newRla.FSC_FechaPrimerPagoInteres__c = Date.today().addDays(1);
		newRla.FSC_FechaPrimerPagoCapital__c = Date.today().addDays(2);

		FSC_RLATriggerHandler.beforeUpdate(
			new List<ResidentialLoanApplication>{ newRla },
			new Map<Id, ResidentialLoanApplication>{ fakeId => oldRla }
		);

		Date expectedUpdated = Date.today().addMonths(6);
		Assert.areEqual(expectedUpdated, newRla.FSC_FechaPrimerPagoInteres__c, 'Debe resincronizar fecha primer pago interés en update.');
		Assert.areEqual(expectedUpdated, newRla.FSC_FechaPrimerPagoCapital__c, 'Debe resincronizar fecha primer pago capital en update.');
	}

}