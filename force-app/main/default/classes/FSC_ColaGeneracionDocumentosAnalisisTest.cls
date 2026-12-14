@IsTest
private class FSC_ColaGeneracionDocumentosAnalisisTest {
	private static final String ESTADO_EN_PROCESO = 'En proceso';
	private static final String SUBESTADO_ANALISIS = 'Análisis de crédito';
	private static final String TIPO_CONSUMO = 'FSC_Solicitud_Credito_Consumo';
	private static final String TIPO_VEHICULO = 'FSC_Solicitud_Credito_Vehiculo';
	private static final String TIPO_HIPOTECARIO = 'FSC_Solicitud_Credito_Hipotecario';
	private static final String TIPO_PYME = 'FSC_Solicitud_Credito_PYME';

	@TestSetup
	static void setup() {
		FSC_FabricaDatosDocumentosAnalisisTest.crearDatosBase();
	}

	@IsTest
	static void shouldUseConsumoTitle_WhenConsumoHasNonVehicleGuarantee() {
		Account cuenta = FSC_FabricaDatosDocumentosAnalisisTest.obtenerCuentaBase();
		ResidentialLoanApplication solicitud = refrescarNombre(FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_CONSUMO,
			ESTADO_EN_PROCESO,
			SUBESTADO_ANALISIS,
			200000,
			true
		));
		insert new FSC_Garantia__c(
			FSC_Residential_Loan_Application__c = solicitud.Id,
			FSC_Clase_de_Garantia__c = 'CARTA COMPROMISO EMPRESARIAL',
			FSC_Tipo_de_Garantia__c = 'CARTA COMPROMISO-RD$'
		);

		Test.startTest();
		System.enqueueJob(new FSC_ColaGeneracionDocumentosAnalisis(new List<Id>{ solicitud.Id }));
		Test.stopTest();

		Set<String> titulos = obtenerTitulos(solicitud.Id);
		Assert.areEqual(
			new Set<String>{
				'Capacidad de Pago - ' + solicitud.Name,
				'Informe de Crédito de Consumo - ' + solicitud.Name
			},
			titulos,
			'Un crédito de consumo con garantía no vehicular ni hipotecaria debe usar el título Informe de Crédito de Consumo.'
		);
	}

	@IsTest
	static void shouldUseHipotecarioTitleAndTemplate_WhenConsumoHasMortgageGuarantee() {
		Account cuenta = FSC_FabricaDatosDocumentosAnalisisTest.obtenerCuentaBase();
		FSC_CreditPolicyGuard.bypassInTests = true;
		ResidentialLoanApplication solicitud = refrescarNombre(FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_CONSUMO,
			ESTADO_EN_PROCESO,
			SUBESTADO_ANALISIS,
			500000,
			true
		));
		insert new FSC_Garantia__c(
			Name = 'Solar o Terreno I1',
			FSC_Residential_Loan_Application__c = solicitud.Id,
			FSC_Clase_de_Garantia__c = 'SOLARES O TERRENOS I1',
			FSC_Tipo_de_Garantia__c = 'SOLARES O TERRENOS-RD$- I1'
		);
		FSC_CreditPolicyGuard.bypassInTests = false;

		Test.startTest();
		Map<String, Object> datos = FSC_ControladorDocumentosAnalisisCredito.construirDatos(
			solicitud.Id,
			FSC_ColaGeneracionDocumentosAnalisis.DOCUMENTO_INFORME
		);
		System.enqueueJob(new FSC_ColaGeneracionDocumentosAnalisis(new List<Id>{ solicitud.Id }));
		Test.stopTest();

		Assert.areEqual(true, (Boolean) datos.get('esHipotecario'), 'Un crédito de consumo con garantía hipotecaria debe activar esHipotecario.');
		Assert.areEqual(true, (Boolean) datos.get('mostrarGarantia'), 'Un crédito de consumo con garantía hipotecaria debe mostrar la sección de garantía.');
		Assert.areEqual(false, (Boolean) datos.get('esVehiculo'), 'Un crédito de consumo con garantía hipotecaria no debe marcar esVehiculo.');
		Assert.areEqual(
			new Set<String>{
				'Capacidad de Pago - ' + solicitud.Name,
				'Informe de Crédito Hipotecario - ' + solicitud.Name
			},
			obtenerTitulos(solicitud.Id),
			'Un crédito de consumo con garantía hipotecaria debe generar el archivo con título Informe de Crédito Hipotecario.'
		);
	}

	@IsTest
	static void shouldGenerateExpectedTitles_ForVehiculoAndPyme() {
		Account cuenta = FSC_FabricaDatosDocumentosAnalisisTest.obtenerCuentaBase();
		ResidentialLoanApplication vehiculo = refrescarNombre(FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_VEHICULO,
			ESTADO_EN_PROCESO,
			SUBESTADO_ANALISIS,
			1200000,
			true
		));
		ResidentialLoanApplication pyme = refrescarNombre(FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_PYME,
			ESTADO_EN_PROCESO,
			SUBESTADO_ANALISIS,
			1500000,
			true
		));

		Test.startTest();
		System.enqueueJob(
			new FSC_ColaGeneracionDocumentosAnalisis(new List<Id>{ vehiculo.Id, pyme.Id })
		);
		Test.stopTest();

		Assert.areEqual(
			new Set<String>{
				'Capacidad de Pago - ' + vehiculo.Name,
				'Informe de Crédito de Consumo - Vehículo - ' + vehiculo.Name
			},
			obtenerTitulos(vehiculo.Id),
			'El crédito vehicular debe usar el título Consumo - Vehículo.'
		);
		Assert.areEqual(
			new Set<String>{ 'Informe de Crédito Pyme - Persona Física - ' + pyme.Name },
			obtenerTitulos(pyme.Id),
			'El crédito PYME debe generar solo el informe PYME.'
		);
	}

	@IsTest
	static void shouldSkipExistingAndNonEligible_WhenNotForced() {
		Account cuenta = FSC_FabricaDatosDocumentosAnalisisTest.obtenerCuentaBase();
		ResidentialLoanApplication elegible = refrescarNombre(FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_CONSUMO,
			ESTADO_EN_PROCESO,
			SUBESTADO_ANALISIS,
			300000,
			true
		));
		ResidentialLoanApplication borrador = FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_CONSUMO,
			'Borrador',
			'Completando información',
			300000,
			true
		);
		ContentVersion informe = FSC_FabricaDatosDocumentosAnalisisTest.crearArchivo(
			elegible.Id,
			'Informe de Crédito de Consumo - ' + elegible.Name
		);
		ContentVersion capacidad = FSC_FabricaDatosDocumentosAnalisisTest.crearArchivo(
			elegible.Id,
			'Capacidad de Pago - ' + elegible.Name
		);
		informe = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :informe.Id];
		capacidad = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :capacidad.Id];

		Test.startTest();
		new FSC_ColaGeneracionDocumentosAnalisis(new List<Id>{ elegible.Id, borrador.Id }).execute(null);
		Test.stopTest();

		Assert.areEqual(
			1,
			[SELECT COUNT() FROM ContentVersion WHERE ContentDocumentId = :informe.ContentDocumentId],
			'No debe duplicar el informe cuando forzarNuevaVersion es falso.'
		);
		Assert.areEqual(
			1,
			[SELECT COUNT() FROM ContentVersion WHERE ContentDocumentId = :capacidad.ContentDocumentId],
			'No debe duplicar capacidad de pago cuando forzarNuevaVersion es falso.'
		);
		Assert.isTrue(
			obtenerTitulos(borrador.Id).isEmpty(),
			'Una solicitud fuera de En proceso - Análisis de crédito no debe procesarse.'
		);
	}

	@IsTest
	static void shouldRegenerateInformeAndReuseLegacyTitleDocument_WhenForced() {
		Account cuenta = FSC_FabricaDatosDocumentosAnalisisTest.obtenerCuentaBase();
		ResidentialLoanApplication solicitud = refrescarNombre(FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_CONSUMO,
			ESTADO_EN_PROCESO,
			SUBESTADO_ANALISIS,
			250000,
			true
		));
		ContentVersion informePrevio = FSC_FabricaDatosDocumentosAnalisisTest.crearArchivo(
			solicitud.Id,
			'Informe de Crédito de Consumo - Vehículo - ' + solicitud.Name
		);
		informePrevio = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :informePrevio.Id];

		Test.startTest();
		new FSC_ColaGeneracionDocumentosAnalisis(new List<Id>{ solicitud.Id }, true).execute(null);
		Test.stopTest();

		ContentDocument docActualizado = [
			SELECT Id, Title, LatestPublishedVersion.VersionNumber
			FROM ContentDocument
			WHERE Id = :informePrevio.ContentDocumentId
		];
		Assert.areEqual(
			'2',
			docActualizado.LatestPublishedVersion.VersionNumber,
			'Debe publicar v2 sobre el mismo ContentDocument.'
		);
		Assert.areEqual(
			'Informe de Crédito de Consumo - ' + solicitud.Name,
			docActualizado.Title,
			'Al regenerar debe corregir el título al formato Consumo.'
		);

		new FSC_ColaGeneracionDocumentosAnalisis(new List<Id>{ solicitud.Id }, true).execute(null);
		ContentDocument docV3 = [
			SELECT LatestPublishedVersion.VersionNumber
			FROM ContentDocument
			WHERE Id = :informePrevio.ContentDocumentId
		];
		Assert.areEqual('3', docV3.LatestPublishedVersion.VersionNumber, 'Debe reutilizar coincidencia exacta de título.');
	}

	@IsTest
	static void shouldReplaceOnlyCapacity_WhenTargetIsCapacidad() {
		Account cuenta = FSC_FabricaDatosDocumentosAnalisisTest.obtenerCuentaBase();
		ResidentialLoanApplication solicitud = refrescarNombre(FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_VEHICULO,
			ESTADO_EN_PROCESO,
			SUBESTADO_ANALISIS,
			1200000,
			true
		));
		ContentVersion informe = FSC_FabricaDatosDocumentosAnalisisTest.crearArchivo(
			solicitud.Id,
			'Informe de Crédito de Consumo - Vehículo - ' + solicitud.Name
		);
		ContentVersion capacidad = FSC_FabricaDatosDocumentosAnalisisTest.crearArchivo(
			solicitud.Id,
			'Capacidad de Pago - ' + solicitud.Name
		);
		informe = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :informe.Id];
		capacidad = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :capacidad.Id];

		Test.startTest();
		new FSC_ColaGeneracionDocumentosAnalisis(
			new List<Id>{ solicitud.Id },
			FSC_ColaGeneracionDocumentosAnalisis.DOCUMENTO_CAPACIDAD
		).execute(null);
		Test.stopTest();

		Assert.areEqual(
			2,
			[SELECT COUNT() FROM ContentVersion WHERE ContentDocumentId = :capacidad.ContentDocumentId],
			'Capacidad de pago debe recibir una nueva versión.'
		);
		Assert.areEqual(
			1,
			[SELECT COUNT() FROM ContentVersion WHERE ContentDocumentId = :informe.ContentDocumentId],
			'El informe debe conservarse sin cambios.'
		);
	}

	@IsTest
	static void shouldChainRemainingIds_WhenBatchExceedsFive() {
		Account cuenta = FSC_FabricaDatosDocumentosAnalisisTest.obtenerCuentaBase();
		List<Id> ids = new List<Id>();
		for (Integer i = 0; i < 6; i++) {
			ResidentialLoanApplication sol = FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
				cuenta.Id,
				TIPO_CONSUMO,
				ESTADO_EN_PROCESO,
				SUBESTADO_ANALISIS,
				150000 + (i * 1000),
				true
			);
			ids.add(sol.Id);
		}

		Test.startTest();
		new FSC_ColaGeneracionDocumentosAnalisis(
			ids,
			FSC_ColaGeneracionDocumentosAnalisis.DOCUMENTO_INFORME
		).execute(null);
		Test.stopTest();

		Integer documentosCreados = 0;
		for (Id solId : ids) {
			if (!obtenerTitulos(solId).isEmpty()) {
				documentosCreados++;
			}
		}
		Assert.areEqual(6, documentosCreados, 'El encadenamiento debe procesar los 6 registros en bloques de 5.');
	}

	@IsTest
	static void shouldValidateTargetAndHelpers() {
		Boolean lanzoError = false;
		try {
			new FSC_ColaGeneracionDocumentosAnalisis(new List<Id>(), 'DOCUMENTO_DESCONOCIDO');
		} catch (FSC_ColaGeneracionDocumentosAnalisis.FSC_ErrorGeneracionDocumentoException error) {
			lanzoError = true;
		}
		Assert.isTrue(lanzoError, 'Un tipo de documento inválido debe lanzar excepción.');

		new FSC_ColaGeneracionDocumentosAnalisis(null).execute(null);
		new FSC_ColaGeneracionDocumentosAnalisis(null, false).execute(null);
		new FSC_ColaGeneracionDocumentosAnalisis(new List<Id>(), 0).execute(null);

		Id fakeId = Account.SObjectType.getDescribe().getKeyPrefix() + '000000000001AAA';
		Map<Id, String> logActual = new Map<Id, String>{ fakeId => null };
		Map<Id, String> logPendiente = new Map<Id, String>();
		FSC_ColaGeneracionDocumentosAnalisis.registrarError(logActual, logPendiente, fakeId, 'Primero');
		FSC_ColaGeneracionDocumentosAnalisis.registrarError(logActual, logPendiente, fakeId, 'Segundo');
		Assert.isTrue(logPendiente.get(fakeId).contains('Primero') && logPendiente.get(fakeId).contains('Segundo'));
		Assert.areEqual('', FSC_ColaGeneracionDocumentosAnalisis.limitar('', 10));
		Assert.areEqual('123...', FSC_ColaGeneracionDocumentosAnalisis.limitar('12345', 3));
	}

	@IsTest
	static void shouldShareWithPendingAnalystAndPersistErrorLog() {
		Account cuenta = FSC_FabricaDatosDocumentosAnalisisTest.obtenerCuentaBase();
		ResidentialLoanApplication solicitud = FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_CONSUMO,
			ESTADO_EN_PROCESO,
			SUBESTADO_ANALISIS,
			220000,
			true
		);
		List<User> usuarios = [
			SELECT Id
			FROM User
			WHERE IsActive = true AND Id != :UserInfo.getUserId() AND UserType = 'Standard'
			LIMIT 1
		];

		try {
			if (!usuarios.isEmpty()) {
				FSC_ColaGeneracionDocumentosAnalisis.testAnalistasPorSolicitud = new Map<Id, Set<Id>>{
					solicitud.Id => new Set<Id>{ usuarios[0].Id, UserInfo.getUserId() }
				};
			}
			Test.startTest();
			new FSC_ColaGeneracionDocumentosAnalisis(
				new List<Id>{ solicitud.Id },
				FSC_ColaGeneracionDocumentosAnalisis.DOCUMENTO_INFORME
			).execute(null);
			Test.stopTest();
		} finally {
			FSC_ColaGeneracionDocumentosAnalisis.testAnalistasPorSolicitud = null;
		}

		if (!usuarios.isEmpty()) {
			List<ContentDocumentLink> enlacesAnalista = [
				SELECT ShareType
				FROM ContentDocumentLink
				WHERE LinkedEntityId = :usuarios[0].Id
			];
			Assert.isFalse(enlacesAnalista.isEmpty(), 'El PDF debe compartirse con el analista pendiente.');
		}

		Id fakeRlaId = ResidentialLoanApplication.SObjectType.getDescribe().getKeyPrefix() + '000000000001AAA';
		FSC_ColaGeneracionDocumentosAnalisis.guardarErrores(
			new Map<Id, String>{ solicitud.Id => 'Error de prueba', fakeRlaId => 'Fallo esperado' }
		);
		ResidentialLoanApplication actualizada = [
			SELECT FSC_LogErrores__c
			FROM ResidentialLoanApplication
			WHERE Id = :solicitud.Id
		];
		Assert.areEqual('Error de prueba', actualizada.FSC_LogErrores__c, 'Debe persistir el log de error en la solicitud.');
	}

	private static ResidentialLoanApplication createMortgageForAnalysis(Id accountId, Decimal amount) {
		ResidentialLoanApplication application = FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			accountId,
			TIPO_HIPOTECARIO,
			ESTADO_EN_PROCESO,
			SUBESTADO_ANALISIS,
			amount,
			false
		);
		application.FSC_Moneda__c = '1';
		FSC_Garantia__c guarantee = new FSC_Garantia__c(
			Name = 'Garantía hipotecaria de análisis',
			FSC_Tipo_de_Garantia__c = 'Hipotecaria',
			FSC_Clase_de_Garantia__c = 'BIENES INMUEBLES',
			FSC_Proposito_Garantia_Hipotecario__c = FSC_ReglaCredito__mdt.getInstance('HipCompraDOP').FSC_Proposito__c,
			FSC_Tipo_de_Inmueble__c = 'Vivienda',
			FSC_Ubicacion__c = 'Santo Domingo',
			FSC_Descripcion_de_la_Garantia__c = 'Apartamento residencial',
			FSC_Valor_Tasado__c = 5000000,
			FSC_Valor_Inmueble__c = 5000000,
			FSC_Precio_de_Venta__c = 4700000,
			FSC_Fecha_Tasacion__c = Date.today()
		);
		FSC_CreditPolicyService.Request plan = new FSC_CreditPolicyService.Request();
		plan.accountId = accountId;
		plan.loanType = 'hipotecario';
		plan.currencyCode = 'DOP';
		plan.amount = amount;
		plan.months = Decimal.valueOf(application.FSC_Plazo_meses__c);
		plan.guarantees.add(FSC_CreditPolicyService.storedGuarantee(guarantee));
		FSC_CreditPolicyGuard.registerPlan(plan);
		insert application;
		application.Name = [SELECT Name FROM ResidentialLoanApplication WHERE Id = :application.Id].Name;
		guarantee.FSC_Residential_Loan_Application__c = application.Id;
		insert guarantee;
		return application;
	}

	private static ResidentialLoanApplication refrescarNombre(ResidentialLoanApplication solicitud) {
		solicitud.Name = [SELECT Name FROM ResidentialLoanApplication WHERE Id = :solicitud.Id].Name;
		return solicitud;
	}

	private static Set<String> obtenerTitulos(Id solicitudId) {
		Set<String> titulos = new Set<String>();
		for (ContentDocumentLink enlace : [
			SELECT ContentDocument.Title
			FROM ContentDocumentLink
			WHERE LinkedEntityId = :solicitudId
			WITH USER_MODE
		]) {
			if (enlace.ContentDocument.Title.startsWith('Crédito ')) {
				continue;
			}
			titulos.add(enlace.ContentDocument.Title);
		}
		return titulos;
	}
}
