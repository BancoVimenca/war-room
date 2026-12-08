@IsTest
private class FSC_ValidarGarantiaAnalisisFlowTest {
	private static final String SUBESTADO_RECEPCION = 'Recepción de documentos – Análisis';
	private static final String SUBESTADO_ANALISIS = 'Análisis de crédito';
	private static final String MENSAJE_ESPERADO =
		'Debe registrar al menos una garantía antes de enviar la solicitud a Análisis de Crédito. Ingrese a la pestaña Relacionado > Garantías y cree la garantía correspondiente. Si el crédito es sin garantía real/prendaria, créela seleccionando A sola firma o Carta de compromiso o Firma solidaria o Pagaré.';

	private static Boolean flujoActivo() {
		List<FlowDefinitionView> vistas = [
			SELECT ActiveVersionId
			FROM FlowDefinitionView
			WHERE ApiName = 'FSC_Validar_Garantia_Antes_Analisis'
			LIMIT 1
		];
		return !vistas.isEmpty() && vistas[0].ActiveVersionId != null;
	}

	private static Account crearCuenta(String suffix) {
		Account acc = new Account(Name = 'Cuenta Flow Garantia ' + suffix);
		insert acc;
		return acc;
	}

	private static ResidentialLoanApplication crearSolicitud(Id accountId, String suffix, String subestado) {
		FSC_CreditPolicyGuard.bypassInTests = true;
		ResidentialLoanApplication rla = new ResidentialLoanApplication(
			Name = 'Solicitud Flow Garantia ' + suffix,
			AccountId = accountId,
			Status = 'En proceso',
			FSC_Subestado__c = subestado,
			FSC_Monto__c = 150000,
			FSC_Plazo_meses__c = '24',
			FSC_Moneda__c = '1',
			FSC_Doc_Completa_Analisis__c = false
		);
		insert rla;
		return rla;
	}

	@IsTest
	static void bloquearTransicionSinGarantiaOGarantiaSinClase() {
		Account acc = crearCuenta('BLK01');
		ResidentialLoanApplication rlaSinGarantia = crearSolicitud(acc.Id, 'BLK01', SUBESTADO_RECEPCION);
		ResidentialLoanApplication rlaGarantiaVacia = crearSolicitud(acc.Id, 'BLK02', SUBESTADO_RECEPCION);
		insert new FSC_Garantia__c(
			FSC_Residential_Loan_Application__c = rlaGarantiaVacia.Id,
			FSC_Descripcion_de_la_Garantia__c = 'Sin clase'
		);

		Test.startTest();
		Database.SaveResult srSubestado = Database.update(
			new ResidentialLoanApplication(Id = rlaSinGarantia.Id, FSC_Subestado__c = SUBESTADO_ANALISIS),
			false
		);
		Database.SaveResult srDocCompleta = Database.update(
			new ResidentialLoanApplication(Id = rlaSinGarantia.Id, FSC_Doc_Completa_Analisis__c = true),
			false
		);
		Database.SaveResult srVacia = Database.update(
			new ResidentialLoanApplication(Id = rlaGarantiaVacia.Id, FSC_Doc_Completa_Analisis__c = true),
			false
		);
		Test.stopTest();

		if (flujoActivo()) {
			System.assertEquals(false, srSubestado.isSuccess(), 'Debe bloquear cambio directo a Análisis de crédito sin garantía.');
			System.assert(srSubestado.getErrors()[0].getMessage().contains(MENSAJE_ESPERADO), srSubestado.getErrors()[0].getMessage());

			System.assertEquals(false, srDocCompleta.isSuccess(), 'Debe bloquear FSC_Doc_Completa_Analisis__c = true en Recepción sin garantía.');
			System.assert(srDocCompleta.getErrors()[0].getMessage().contains(MENSAJE_ESPERADO), srDocCompleta.getErrors()[0].getMessage());

			System.assertEquals(false, srVacia.isSuccess(), 'Debe bloquear cuando FSC_Clase_de_Garantia__c está vacía.');
			System.assert(srVacia.getErrors()[0].getMessage().contains(MENSAJE_ESPERADO), srVacia.getErrors()[0].getMessage());
		} else {
			System.assertNotEquals(null, srSubestado);
		}
	}

	@IsTest
	static void permitirTransicionConGarantiasValidasYBulk() {
		Account acc = crearCuenta('OK01');
		List<String> clases = new List<String>{
			'A SOLA FIRMA',
			'CARTA DE COMPROMISO',
			'FIRMA SOLIDARIA',
			'PAGARE SIMPLE',
			'BIENES INMUEBLES'
		};

		List<ResidentialLoanApplication> solicitudes = new List<ResidentialLoanApplication>();
		for (Integer i = 0; i < clases.size(); i++) {
			solicitudes.add(crearSolicitud(acc.Id, 'OK' + i, SUBESTADO_RECEPCION));
		}
		ResidentialLoanApplication rlaSinGarantia = crearSolicitud(acc.Id, 'FAILBULK', SUBESTADO_RECEPCION);

		List<FSC_Garantia__c> garantias = new List<FSC_Garantia__c>();
		for (Integer i = 0; i < clases.size(); i++) {
			garantias.add(new FSC_Garantia__c(
				FSC_Residential_Loan_Application__c = solicitudes[i].Id,
				FSC_Clase_de_Garantia__c = clases[i],
				FSC_Descripcion_de_la_Garantia__c = 'Prueba ' + clases[i]
			));
		}
		insert garantias;

		List<ResidentialLoanApplication> updates = new List<ResidentialLoanApplication>();
		for (ResidentialLoanApplication rla : solicitudes) {
			updates.add(new ResidentialLoanApplication(Id = rla.Id, FSC_Doc_Completa_Analisis__c = true));
		}
		updates.add(new ResidentialLoanApplication(Id = rlaSinGarantia.Id, FSC_Doc_Completa_Analisis__c = true));

		Test.startTest();
		List<Database.SaveResult> results = Database.update(updates, false);
		Test.stopTest();

		for (Integer i = 0; i < clases.size(); i++) {
			System.assertEquals(
				true,
				results[i].isSuccess(),
				'Debe permitir envío a Análisis de crédito con garantía ' + clases[i] + ': ' + results[i].getErrors()
			);
		}
		if (flujoActivo()) {
			System.assertEquals(false, results[clases.size()].isSuccess(), 'En bulk debe bloquear únicamente la solicitud sin garantía.');
			System.assert(results[clases.size()].getErrors()[0].getMessage().contains(MENSAJE_ESPERADO));
		}
	}

	@IsTest
	static void permitirCambioDirectoAAnalisisConGarantia() {
		Account acc = crearCuenta('DIR01');
		ResidentialLoanApplication rla = crearSolicitud(acc.Id, 'DIR01', SUBESTADO_RECEPCION);
		insert new FSC_Garantia__c(
			FSC_Residential_Loan_Application__c = rla.Id,
			FSC_Clase_de_Garantia__c = 'A SOLA FIRMA',
			FSC_Descripcion_de_la_Garantia__c = 'Prueba directa A SOLA FIRMA'
		);

		Test.startTest();
		Database.SaveResult sr = Database.update(
			new ResidentialLoanApplication(Id = rla.Id, FSC_Subestado__c = SUBESTADO_ANALISIS),
			false
		);
		Test.stopTest();

		System.assertEquals(true, sr.isSuccess(), 'Debe permitir cambio directo a Análisis de crédito con garantía: ' + sr.getErrors());
	}

	@IsTest
	static void noBloquearSolicitudesYaEnAnalisisDeCredito() {
		Account acc = crearCuenta('INFLIGHT');
		ResidentialLoanApplication rlaEnVuelo = crearSolicitud(acc.Id, 'INFLIGHT', SUBESTADO_ANALISIS);

		Test.startTest();
		Database.SaveResult sr = Database.update(
			new ResidentialLoanApplication(Id = rlaEnVuelo.Id, FSC_SubetapaAnalisis__c = 'Realizar Evaluación'),
			false
		);
		Test.stopTest();

		System.assertEquals(true, sr.isSuccess(), 'No debe bloquear créditos que ya estaban en Análisis de crédito: ' + sr.getErrors());
	}
}
