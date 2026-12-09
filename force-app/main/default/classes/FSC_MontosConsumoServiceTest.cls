@IsTest
private class FSC_MontosConsumoServiceTest {
	@IsTest
	static void guardaMontosDelDeudorYRecalculaComite() {
		FSC_CreditPolicyGuard.bypassInTests = true;
		Account cuenta = new Account(Name = 'Deudor refinanciamiento');
		insert cuenta;
		FinServ__FinancialAccount__c tarjeta = crearProducto(cuenta.Id, 'CreditCard', 'REF-001', 'Tarjetas de crédito', 15000);
		FinServ__FinancialAccount__c ahorro = crearProducto(cuenta.Id, 'SavingsAccount', 'REF-002', 'Cuentas de ahorro', 7000);
		insert new List<FinServ__FinancialAccount__c>{ tarjeta, ahorro };

		ResidentialLoanApplication solicitud = new ResidentialLoanApplication(
			Name = 'Solicitud de prueba de refinanciamiento',
			AccountId = cuenta.Id,
			RecordTypeId = FSC_MontosConsumoService.CONSUMO_RECORD_TYPE_ID,
			Status = 'En proceso',
			FSC_Subestado__c = 'En Motor Buró',
			FSC_Resultado_Buro__c = 'Referido',
			FSC_EsRefinanciamiento__c = true,
			FSC_Monto__c = 50000,
			FSC_Plazo_meses__c = '24'
		);
		insert solicitud;
		LoanApplicant deudor = FSC_FabricaDatosDocumentosAnalisisTest.crearParticipante(solicitud.Id, 'Deudor', 'Deudor', 45000, 0);
		LoanApplicant codeudor = FSC_FabricaDatosDocumentosAnalisisTest.crearParticipante(solicitud.Id, 'Co-Deudor', 'Codeudor', 45000, 0);
		FSC_FabricaDatosDocumentosAnalisisTest.crearTarjetaExterna(deudor.Id, 8000);
		FSC_FabricaDatosDocumentosAnalisisTest.crearTarjetaExterna(codeudor.Id, 30000);

		Test.startTest();
		Set<Id> productos = new Map<Id, FinServ__FinancialAccount__c>(FSC_MontosConsumoService.obtenerProductos(cuenta.Id)).keySet();
		Assert.isTrue(productos.contains(tarjeta.Id) && !productos.contains(ahorro.Id));

		// El ahorro y la facilidad externa del codeudor quedan fuera de los montos.
		List<Id> seleccion = new List<Id>{ tarjeta.Id, ahorro.Id };
		guardarMontos(solicitud.Id, seleccion);
		verificarMontos(solicitud.Id, 8000, 15000, 65000);

		ResidentialLoanApplication conIds = [SELECT FSC_ProductosRefinanciarIds__c FROM ResidentialLoanApplication WHERE Id = :solicitud.Id];
		Assert.areEqual(JSON.serialize(new List<Id>{ tarjeta.Id }), conIds.FSC_ProductosRefinanciarIds__c);

		update new ResidentialLoanApplication(Id = solicitud.Id, FSC_Monto__c = 60000);
		verificarMontos(solicitud.Id, 8000, 15000, 75000);

		update new ResidentialLoanApplication(Id = solicitud.Id, FSC_EsRefinanciamiento__c = false);
		guardarMontos(solicitud.Id, seleccion);
		verificarMontos(solicitud.Id, 8000, 0, 60000);

		update new ResidentialLoanApplication(Id = solicitud.Id, FSC_EsConsolidacionDeudas__c = true, FSC_DeudaConsolidadaBV__c = 20000);
		Test.stopTest();
		verificarMontos(solicitud.Id, 8000, 0, 80000);
	}

	@IsTest
	static void regla2APriorizaRefinanciamientoSobreConsolidacion() {
		FSC_CreditPolicyGuard.bypassInTests = true;
		Account cuenta = new Account(Name = 'Deudor regla 2A');
		insert cuenta;
		FinServ__FinancialAccount__c tarjeta1 = crearProducto(cuenta.Id, 'CreditCard', 'TC-001', 'Tarjetas de crédito', 15000);
		FinServ__FinancialAccount__c tarjeta2 = crearProducto(cuenta.Id, 'CreditCard', 'TC-002', 'Tarjetas de crédito', 40000);
		insert new List<FinServ__FinancialAccount__c>{ tarjeta1, tarjeta2 };

		ResidentialLoanApplication solicitud = new ResidentialLoanApplication(
			Name = 'Solicitud regla 2A',
			AccountId = cuenta.Id,
			RecordTypeId = FSC_MontosConsumoService.CONSUMO_RECORD_TYPE_ID,
			Status = 'En proceso',
			FSC_Subestado__c = 'Recepción de documentos – Análisis',
			FSC_Resultado_Buro__c = 'Referido',
			FSC_EsConsolidacionDeudas__c = true,
			FSC_EsRefinanciamiento__c = false,
			FSC_Monto__c = 100000,
			FSC_Plazo_meses__c = '36'
		);
		insert solicitud;

		Test.startTest();
		FSC_MontosConsumoService.ContextoRefinanciamientoDTO inicial = FSC_MontosConsumoService.obtenerContextoRefinanciamiento(solicitud.Id);
		Assert.isTrue(inicial.esConsumo, 'Debe reconocer solicitud de Consumo.');
		Assert.isTrue(inicial.puedeEditar, 'Debe ser editable antes de Análisis de crédito.');
		Assert.areEqual(2, inicial.productos.size(), 'Debe listar los 2 productos BV del titular.');

		// Ambas casillas marcadas: selecciona solo tarjeta2 (40,000) y excluye tarjeta1 (15,000).
		FSC_MontosConsumoService.ContextoRefinanciamientoDTO actualizado = FSC_MontosConsumoService.actualizarRefinanciamiento(
			solicitud.Id,
			true,
			true,
			new List<Id>{ tarjeta2.Id }
		);
		Assert.isTrue(actualizado.esConsolidacion && actualizado.esRefinanciamiento);
		Assert.isTrue(actualizado.seleccionPersistida);
		Assert.areEqual(1, actualizado.productosSeleccionadosIds.size());
		Assert.areEqual(tarjeta2.Id, actualizado.productosSeleccionadosIds[0]);
		verificarMontos(solicitud.Id, 0, 40000, 140000);

		// Ambas casillas marcadas sin seleccionar productos: Monto a refinanciar = 0 y Monto comité = 100,000.
		FSC_MontosConsumoService.actualizarRefinanciamiento(solicitud.Id, true, true, new List<Id>());
		verificarMontos(solicitud.Id, 0, 0, 100000);

		// Solo consolidación sin refinanciamiento: suma deuda BV total (55,000) + 100,000 = 155,000.
		FSC_MontosConsumoService.actualizarRefinanciamiento(solicitud.Id, true, false, new List<Id>{ tarjeta1.Id });
		verificarMontos(solicitud.Id, 0, 0, 155000);

		// Verifica recálculo del trigger manteniendo Regla 2A cuando ambas casillas están activas.
		FSC_MontosConsumoService.actualizarRefinanciamiento(solicitud.Id, true, true, new List<Id>{ tarjeta2.Id });
		update new ResidentialLoanApplication(Id = solicitud.Id, FSC_Monto__c = 120000);
		Test.stopTest();
		verificarMontos(solicitud.Id, 0, 40000, 160000);
	}

	@IsTest
	static void bloqueaEdicionEnAnalisisYAprobadaYCerrada() {
		FSC_CreditPolicyGuard.bypassInTests = true;
		Account cuenta = new Account(Name = 'Deudor bloqueos');
		insert cuenta;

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
			FSC_MontosConsumoService.actualizarRefinanciamiento(solicitud.Id, true, true, new List<Id>());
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
	static void rechazaSolicitudSinIdYNoConsumo() {
		Assert.isTrue(FSC_MontosConsumoService.obtenerProductos(null).isEmpty());
		Assert.areEqual(50000, FSC_MontosConsumoService.calcularMontoComite(10000, 5000, 50000));
		try {
			guardarMontos(null, new List<Id>());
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
			FSC_MontosConsumoService.actualizarRefinanciamiento(null, false, false, null);
			Assert.fail('actualizarRefinanciamiento debe rechazar Id nulo.');
		} catch (AuraHandledException esperada) {
			Assert.isNotNull(esperada.getMessage());
		}
	}

	private static void guardarMontos(Id solicitudId, List<Id> seleccion) {
		new FSC_MontosConsumoService().call('guardarMontos', new Map<String, Object>{
			'input' => new Map<String, Object>{ 'solicitudId' => solicitudId, 'productosSeleccionados' => JSON.serialize(seleccion) },
			'output' => new Map<String, Object>()
		});
	}

	private static void verificarMontos(Id solicitudId, Decimal externo, Decimal refinanciar, Decimal comite) {
		ResidentialLoanApplication solicitud = [
			SELECT FSC_MontoFacilidadesInstituciones__c, FSC_MontoARefinanciar__c, FSC_MontoComite__c
			FROM ResidentialLoanApplication
			WHERE Id = :solicitudId
		];
		Assert.isTrue(
			solicitud.FSC_MontoFacilidadesInstituciones__c == externo &&
			solicitud.FSC_MontoARefinanciar__c == refinanciar &&
			solicitud.FSC_MontoComite__c == comite,
			'Los montos guardados deben coincidir con los importes esperados. Actual: externo=' +
			solicitud.FSC_MontoFacilidadesInstituciones__c + ', refinanciar=' + solicitud.FSC_MontoARefinanciar__c +
			', comite=' + solicitud.FSC_MontoComite__c
		);
	}

	private static FinServ__FinancialAccount__c crearProducto(Id cuentaId, String tipo, String numero, String linea, Decimal saldo) {
		return new FinServ__FinancialAccount__c(
			Name = numero,
			FinServ__FinancialAccountNumber__c = numero,
			FinServ__PrimaryOwner__c = cuentaId,
			FIN_Linea_de_producto__c = linea,
			FIN_Moneda__c = 'DOP',
			FinServ__Status__c = 'VIGENTE',
			FinServ__Balance__c = saldo,
			RecordTypeId = FinServ__FinancialAccount__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
				.get(tipo).getRecordTypeId()
		);
	}
}
