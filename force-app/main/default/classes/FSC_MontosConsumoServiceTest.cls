@IsTest
private class FSC_MontosConsumoServiceTest {
	@IsTest
	static void guardaMontosDelDeudorYRecalculaComite() {
		FSC_CreditPolicyGuard.bypassInTests = true;
		Account cuenta = crearCuentaDeudor('Deudor refinanciamiento');
		FinServ__FinancialAccount__c prestamoVigente = crearProducto(cuenta.Id, 'LoanAccount', 'PRE-001', 'Préstamos', 'VIGENTE', 40000);
		FinServ__FinancialAccount__c prestamoMora = crearProducto(cuenta.Id, 'LoanAccount', 'PRE-002', 'Préstamos', 'MORA', 25000);
		FinServ__FinancialAccount__c tarjetaVigente = crearProducto(cuenta.Id, 'CreditCard', 'REF-001', 'Tarjetas de crédito', 'VIGENTE', 15000);
		FinServ__FinancialAccount__c ahorro = crearProducto(cuenta.Id, 'SavingsAccount', 'REF-002', 'Cuentas de ahorro', 'VIGENTE', 7000);
		insert new List<FinServ__FinancialAccount__c>{ prestamoVigente, prestamoMora, tarjetaVigente, ahorro };

		ResidentialLoanApplication solicitud = new ResidentialLoanApplication(
			Name = 'Solicitud de prueba de refinanciamiento',
			AccountId = cuenta.Id,
			RecordTypeId = FSC_MontosConsumoService.CONSUMO_RECORD_TYPE_ID,
			Status = 'En proceso',
			FSC_Subestado__c = 'En Motor Buró',
			FSC_Resultado_Buro__c = 'Referido',
			FSC_EsRefinanciamiento__c = true,
			FSC_EsConsolidacionDeudas__c = true,
			FSC_Monto__c = 50000,
			FSC_Plazo_meses__c = '24'
		);
		insert solicitud;
		LoanApplicant deudor = FSC_FabricaDatosDocumentosAnalisisTest.crearParticipante(solicitud.Id, 'Deudor', 'Deudor', 45000, 0);
		LoanApplicant codeudor = FSC_FabricaDatosDocumentosAnalisisTest.crearParticipante(solicitud.Id, 'Co-Deudor', 'Codeudor', 45000, 0);
		FSC_Facilidad_Otra_Institucion__c externaDeudor = FSC_FabricaDatosDocumentosAnalisisTest.crearTarjetaExterna(deudor.Id, 8000);
		FSC_FabricaDatosDocumentosAnalisisTest.crearTarjetaExterna(codeudor.Id, 30000);

		Test.startTest();
		Set<Id> productos = new Map<Id, FinServ__FinancialAccount__c>(FSC_MontosConsumoService.obtenerProductos(cuenta.Id)).keySet();
		Assert.isTrue(productos.contains(prestamoVigente.Id) && productos.contains(tarjetaVigente.Id));
		Assert.isFalse(productos.contains(prestamoMora.Id), 'Préstamos en MORA no deben incluirse.');
		Assert.isFalse(productos.contains(ahorro.Id), 'Cuentas de ahorro no deben incluirse.');

		// Deuda Actual BV calculada por trigger en insert: 40,000 + 25,000 + 15,000 = 80,000 (DeudaConsolidadaBV incluye MORA).
		// En Refinanciamiento se intenta incluir préstamo vigente + tarjeta + ahorro -> solo suma préstamo vigente (40,000).
		// En Consolidación se incluye préstamo vigente (40,000) + tarjeta vigente (15,000) + facilidad externa del deudor (8,000) = 63,000.
		String payloadOmni = JSON.serialize(new Map<String, Object>{
			'refinanciamientoIds' => new List<Id>{ prestamoVigente.Id, tarjetaVigente.Id, ahorro.Id },
			'consolidacionBvIds' => new List<Id>{ prestamoVigente.Id, tarjetaVigente.Id, ahorro.Id },
			'consolidacionExternas' => new List<Object>{
				new Map<String, Object>{
					'id' => externaDeudor.Id,
					'entidad' => externaDeudor.FSC_EntidadFinanciera__c,
					'tipoFacilidad' => externaDeudor.FSC_TipoFacilidad__c,
					'facilidad' => externaDeudor.FSC_Facilidad__c,
					'balance' => 8000
				}
			}
		});
		guardarMontosRaw(solicitud.Id, payloadOmni);
		// Monto Comité = Monto (50,000) + (Deuda Actual BV 80,000 - Refinanciado 40,000) = 90,000.
		verificarMontos(solicitud.Id, 8000, 40000, 63000, 90000);

		// Al actualizar monto del crédito a 60,000, Monto Comité = 60,000 + (80,000 - 40,000) = 100,000.
		update new ResidentialLoanApplication(Id = solicitud.Id, FSC_Monto__c = 60000);
		verificarMontos(solicitud.Id, 8000, 40000, 63000, 100000);

		// Incluso con ambos flags en false, Monto Comité sigue siendo Monto (60,000) + Deuda BV (80,000) = 140,000.
		update new ResidentialLoanApplication(Id = solicitud.Id, FSC_EsRefinanciamiento__c = false, FSC_EsConsolidacionDeudas__c = false);
		guardarMontosRaw(solicitud.Id, payloadOmni);
		Test.stopTest();
		verificarMontos(solicitud.Id, 8000, 0, 0, 140000);
	}

	@IsTest
	static void seleccionIndependienteEnRecordPage() {
		FSC_CreditPolicyGuard.bypassInTests = true;
		Account cuenta = crearCuentaDeudor('Deudor seleccion independiente');
		FinServ__FinancialAccount__c prestamo = crearProducto(cuenta.Id, 'LoanAccount', 'PRE-100', 'Préstamos', 'VIGENTE', 100000);
		FinServ__FinancialAccount__c tarjeta = crearProducto(cuenta.Id, 'CreditCard', 'TC-100', 'Tarjetas de crédito', 'VIGENTE', 25000);
		insert new List<FinServ__FinancialAccount__c>{ prestamo, tarjeta };

		ResidentialLoanApplication solicitud = new ResidentialLoanApplication(
			Name = 'Solicitud seleccion independiente',
			AccountId = cuenta.Id,
			RecordTypeId = FSC_MontosConsumoService.CONSUMO_RECORD_TYPE_ID,
			Status = 'En proceso',
			FSC_Subestado__c = 'Recepción de documentos – Análisis',
			FSC_Resultado_Buro__c = 'Referido',
			FSC_EsConsolidacionDeudas__c = false,
			FSC_EsRefinanciamiento__c = false,
			FSC_Monto__c = 200000,
			FSC_Plazo_meses__c = '36'
		);
		insert solicitud;
		LoanApplicant deudor = FSC_FabricaDatosDocumentosAnalisisTest.crearParticipante(solicitud.Id, 'Deudor', 'Deudor', 60000, 0);
		FSC_Facilidad_Otra_Institucion__c externa = FSC_FabricaDatosDocumentosAnalisisTest.crearTarjetaExterna(deudor.Id, 12000);

		Test.startTest();
		FSC_MontosConsumoService.ContextoRefinanciamientoDTO inicial = FSC_MontosConsumoService.obtenerContextoRefinanciamiento(solicitud.Id);
		Assert.isTrue(inicial.esConsumo && inicial.puedeEditar);
		Assert.areEqual(1, inicial.productosRefinanciamiento.size(), 'Refinanciamiento solo debe listar préstamos vigentes.');
		Assert.areEqual(prestamo.Id, inicial.productosRefinanciamiento[0].id);
		Assert.areEqual(3, inicial.productosConsolidacion.size(), 'Consolidación debe listar préstamo BV + TC BV + facilidad externa.');

		// 1. Solo Refinanciamiento: aunque se pase la TC, se ignora y solo cuenta el préstamo (100,000).
		// Monto Comité = 200,000 + (Deuda BV 125,000 - Refinanciado 100,000) = 225,000.
		FSC_MontosConsumoService.actualizarRefinanciamiento(
			solicitud.Id,
			false,
			true,
			new List<Id>{ prestamo.Id, tarjeta.Id },
			new List<Id>{ tarjeta.Id }
		);
		verificarMontos(solicitud.Id, 12000, 100000, 0, 225000);

		// 2. Solo Consolidación: selecciona TC BV (25,000) + facilidad externa (12,000) = 37,000.
		// Sin Refinanciamiento: Monto Comité = 200,000 + Deuda BV (125,000) = 325,000.
		FSC_MontosConsumoService.actualizarRefinanciamiento(
			solicitud.Id,
			true,
			false,
			new List<Id>{ prestamo.Id },
			new List<Id>{ tarjeta.Id, externa.Id }
		);
		verificarMontos(solicitud.Id, 12000, 0, 37000, 325000);

		// 3. Ambos activos de forma independiente: Refinanciamiento = préstamo (100,000), Consolidación = TC + externa (37,000).
		// Monto Comité = 200,000 + (Deuda BV 125,000 - Refinanciado 100,000) = 225,000.
		FSC_MontosConsumoService.ContextoRefinanciamientoDTO ambos = FSC_MontosConsumoService.actualizarRefinanciamiento(
			solicitud.Id,
			true,
			true,
			new List<Id>{ prestamo.Id },
			new List<Id>{ tarjeta.Id, externa.Id }
		);
		Test.stopTest();
		Assert.areEqual(1, ambos.productosSeleccionadosIds.size());
		Assert.areEqual(2, ambos.productosConsolidarIds.size());
		verificarMontos(solicitud.Id, 12000, 100000, 37000, 225000);
	}

	@IsTest
	static void bloqueaEdicionEnAnalisisYAprobadaYCerrada() {
		FSC_CreditPolicyGuard.bypassInTests = true;
		Account cuenta = crearCuentaDeudor('Deudor bloqueos');

		ResidentialLoanApplication solicitud = new ResidentialLoanApplication(
			Name = 'Solicitud bloqueo etapas',
			AccountId = cuenta.Id,
			RecordTypeId = FSC_MontosConsumoService.CONSUMO_RECORD_TYPE_ID,
			Status = 'En proceso',
			FSC_Subestado__c = 'Análisis de crédito',
			FSC_Monto__c = 80000,
			FSC_Plazo_meses__c = '24'
		);
		insert solicitud;

		Test.startTest();
		FSC_MontosConsumoService.ContextoRefinanciamientoDTO enAnalisis = FSC_MontosConsumoService.obtenerContextoRefinanciamiento(solicitud.Id);
		Assert.isFalse(enAnalisis.puedeEditar, 'En Análisis de crédito debe ser solo lectura.');
		Assert.isNotNull(enAnalisis.motivoSoloLectura);
		try {
			FSC_MontosConsumoService.actualizarRefinanciamiento(solicitud.Id, true, true, new List<Id>(), new List<Id>());
			Assert.fail('Debe bloquear actualización en Análisis de crédito.');
		} catch (AuraHandledException esperada) {
			Assert.isTrue(esperada.getMessage().contains('Análisis de crédito'));
		}

		update new ResidentialLoanApplication(Id = solicitud.Id, FSC_Subestado__c = 'Recepción de documentos – Análisis', FSC_SolicitudAprobadaPorComite__c = true);
		FSC_MontosConsumoService.ContextoRefinanciamientoDTO aprobada = FSC_MontosConsumoService.obtenerContextoRefinanciamiento(solicitud.Id);
		Assert.isFalse(aprobada.puedeEditar, 'Una solicitud aprobada debe ser solo lectura.');

		ResidentialLoanApplication cerradaRec = new ResidentialLoanApplication(
			Name = 'Solicitud cerrada bloqueo',
			AccountId = cuenta.Id,
			RecordTypeId = FSC_MontosConsumoService.CONSUMO_RECORD_TYPE_ID,
			Status = 'Cerrada Perdida',
			FSC_Subestado__c = 'Rechazada por cliente',
			FSC_Monto__c = 80000,
			FSC_Plazo_meses__c = '24'
		);
		insert cerradaRec;
		FSC_MontosConsumoService.ContextoRefinanciamientoDTO cerrada = FSC_MontosConsumoService.obtenerContextoRefinanciamiento(cerradaRec.Id);
		Assert.isFalse(cerrada.puedeEditar, 'Una solicitud cerrada debe ser solo lectura.');
		Test.stopTest();
	}

	@IsTest
	static void preservaSeleccionesEnLecturaAbiertaDuranteAnalisis() {
		FSC_CreditPolicyGuard.bypassInTests = true;
		Account cuenta = crearCuentaDeudor('Deudor lectura abierta');
		FinServ__FinancialAccount__c prestamo = crearProducto(cuenta.Id, 'LoanAccount', 'PRE-HIST-1', 'Préstamos', 'VIGENTE', 30000);
		FinServ__FinancialAccount__c tarjeta = crearProducto(cuenta.Id, 'CreditCard', 'TC-HIST-1', 'Tarjetas de crédito', 'VIGENTE', 12000);
		insert new List<FinServ__FinancialAccount__c>{ prestamo, tarjeta };

		ResidentialLoanApplication solicitud = new ResidentialLoanApplication(
			Name = 'Solicitud lectura abierta análisis',
			AccountId = cuenta.Id,
			RecordTypeId = FSC_MontosConsumoService.CONSUMO_RECORD_TYPE_ID,
			Status = 'En proceso',
			FSC_Subestado__c = 'En Motor Buró',
			FSC_Monto__c = 100000,
			FSC_Plazo_meses__c = '24'
		);
		insert solicitud;

		FSC_MontosConsumoService.actualizarRefinanciamiento(
			solicitud.Id,
			true,
			true,
			new List<Id>{ prestamo.Id },
			new List<Id>{ prestamo.Id, tarjeta.Id }
		);

		// Simular que luego de guardar y pasar a Análisis de crédito cambia el estado/balance de una facilidad seleccionada.
		update new List<FinServ__FinancialAccount__c>{
			new FinServ__FinancialAccount__c(Id = prestamo.Id, FinServ__Status__c = 'CANCELADO', FinServ__Balance__c = 0)
		};
		insert new FSC_Garantia__c(
			FSC_Residential_Loan_Application__c = solicitud.Id,
			FSC_Clase_de_Garantia__c = 'A sola firma',
			FSC_Descripcion_de_la_Garantia__c = 'Garantía prueba lectura abierta'
		);
		update new ResidentialLoanApplication(Id = solicitud.Id, FSC_Subestado__c = 'Análisis de crédito');

		Test.startTest();
		FSC_MontosConsumoService.ContextoRefinanciamientoDTO dto = FSC_MontosConsumoService.obtenerContextoRefinanciamiento(solicitud.Id);
		Test.stopTest();

		Assert.isFalse(dto.puedeEditar, 'En Análisis de crédito debe estar en solo lectura.');
		Assert.isTrue(dto.esRefinanciamiento, 'Debe conservar esRefinanciamiento en lectura abierta.');
		Assert.isTrue(dto.esConsolidacion, 'Debe conservar esConsolidacion en lectura abierta.');
		Assert.isTrue(dto.productosSeleccionadosIds.contains(prestamo.Id), 'Debe preservar préstamo seleccionado aunque ya no esté vigente.');
		Assert.isTrue(dto.productosConsolidarIds.contains(prestamo.Id) && dto.productosConsolidarIds.contains(tarjeta.Id), 'Debe preservar todas las facilidades consolidadas.');
	}

	@IsTest
	static void rechazaSolicitudSinIdYNoConsumo() {
		Assert.isTrue(FSC_MontosConsumoService.obtenerProductos(null).isEmpty());
		Assert.areEqual(60000, FSC_MontosConsumoService.calcularMontoComite(10000, 5000, 50000));
		Assert.areEqual(55000, FSC_MontosConsumoService.calcularMontoComite(false, true, 10000, 5000, 50000));
		Assert.areEqual(859408.17, FSC_MontosConsumoService.calcularMontoComite(true, true, 387439.72, 328031.55, 800000));
		Assert.areEqual(50000, FSC_MontosConsumoService.calcularMontoComite(false, true, 4000, 5000, 50000));
		try {
			guardarMontosRaw(null, '[]');
			Assert.fail('La solicitud sin Id debe rechazarse.');
		} catch (FSC_MontosConsumoService.MontosConsumoException esperada) {
			// La validación se ejecuta antes de consultar la solicitud.
		}
		try {
			FSC_MontosConsumoService.obtenerContextoRefinanciamiento(null);
			Assert.fail('obtenerContextoRefinanciamiento debe rechazar Id nulo.');
		} catch (AuraHandledException esperada) {
			Assert.isNotNull(esperada.getMessage());
		}
		try {
			FSC_MontosConsumoService.actualizarRefinanciamiento(null, false, false, null, null);
			Assert.fail('actualizarRefinanciamiento debe rechazar Id nulo.');
		} catch (AuraHandledException esperada) {
			Assert.isNotNull(esperada.getMessage());
		}
	}

	private static Account crearCuentaDeudor(String nombre) {
		Test.setMock(HttpCalloutMock.class, new OkCalloutMock());
		Id personRtId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get('PersonAccount').getRecordTypeId();
		Account cuenta = new Account(
			RecordTypeId = personRtId,
			FirstName = 'Test',
			LastName = nombre,
			ACC_Estado__c = 'ACTIVO'
		);
		insert cuenta;
		return cuenta;
	}

	private class OkCalloutMock implements HttpCalloutMock {
		public HttpResponse respond(HttpRequest req) {
			HttpResponse res = new HttpResponse();
			res.setStatusCode(200);
			res.setBody('{"ok":true}');
			return res;
		}
	}

	private static void guardarMontosRaw(Id solicitudId, String payload) {
		new FSC_MontosConsumoService().call('guardarMontos', new Map<String, Object>{
			'input' => new Map<String, Object>{ 'solicitudId' => solicitudId, 'productosSeleccionados' => payload },
			'output' => new Map<String, Object>()
		});
	}

	private static void verificarMontos(Id solicitudId, Decimal externo, Decimal refinanciar, Decimal consolidar, Decimal comite) {
		ResidentialLoanApplication solicitud = [
			SELECT FSC_MontoFacilidadesInstituciones__c, FSC_MontoARefinanciar__c, FSC_MontoAConsolidar__c, FSC_MontoComite__c
			FROM ResidentialLoanApplication
			WHERE Id = :solicitudId
		];
		Assert.isTrue(
			solicitud.FSC_MontoFacilidadesInstituciones__c == externo &&
			solicitud.FSC_MontoARefinanciar__c == refinanciar &&
			solicitud.FSC_MontoAConsolidar__c == consolidar &&
			solicitud.FSC_MontoComite__c == comite,
			'Los montos guardados deben coincidir con los importes esperados. Actual: externo=' +
			solicitud.FSC_MontoFacilidadesInstituciones__c + ', refinanciar=' + solicitud.FSC_MontoARefinanciar__c +
			', consolidar=' + solicitud.FSC_MontoAConsolidar__c + ', comite=' + solicitud.FSC_MontoComite__c
		);
	}

	private static FinServ__FinancialAccount__c crearProducto(
		Id cuentaId,
		String tipo,
		String numero,
		String linea,
		String estado,
		Decimal saldo
	) {
		return new FinServ__FinancialAccount__c(
			Name = numero,
			FinServ__FinancialAccountNumber__c = numero,
			FinServ__PrimaryOwner__c = cuentaId,
			FIN_Linea_de_producto__c = linea,
			FIN_Moneda__c = 'DOP',
			FinServ__Status__c = estado,
			FinServ__Balance__c = saldo,
			RecordTypeId = FinServ__FinancialAccount__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
				.get(tipo).getRecordTypeId()
		);
	}
}
