@IsTest
private class FSC_GarantiaAnalisisValidatorTest {
	private static final String SUBESTADO_RECEPCION = 'Recepción de documentos – Análisis';
	private static final String SUBESTADO_ANALISIS = 'Análisis de crédito';

	private static Account crearCuenta(String suffix) {
		Account acc = new Account(Name = 'Cuenta Garantia Test ' + suffix);
		insert acc;
		return acc;
	}

	private static ResidentialLoanApplication crearSolicitud(Id accountId, String suffix, String subestado) {
		FSC_CreditPolicyGuard.bypassInTests = true;
		ResidentialLoanApplication rla = new ResidentialLoanApplication(
			Name = 'Solicitud Garantia ' + suffix,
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

	private static FSC_Garantia__c crearGarantia(Id rlaId, String claseGarantia) {
		FSC_Garantia__c garantia = new FSC_Garantia__c(
			FSC_Residential_Loan_Application__c = rlaId,
			FSC_Clase_de_Garantia__c = claseGarantia,
			FSC_Descripcion_de_la_Garantia__c = 'Garantia de prueba ' + claseGarantia
		);
		insert garantia;
		return garantia;
	}

	@IsTest
	static void bloquearEnvioControllerSinGarantia() {
		Account acc = crearCuenta('CTRL01');
		ResidentialLoanApplication rla = crearSolicitud(acc.Id, 'CTRL01', SUBESTADO_RECEPCION);

		System.assertEquals(false, FSC_RlaAccionesController.tieneGarantiaParaAnalisis(null));
		System.assertEquals(false, FSC_RlaAccionesController.tieneGarantiaParaAnalisis(acc.Id));
		System.assertEquals(false, FSC_RlaAccionesController.tieneGarantiaParaAnalisis(rla.Id));

		Boolean thrown = false;
		String msg = '';
		try {
			FSC_RlaAccionesController.marcarDocCompletaAnalisis(rla.Id);
		} catch (AuraHandledException e) {
			thrown = true;
			msg = e.getMessage();
		}
		System.assertEquals(true, thrown, 'Debe bloquear marcarDocCompletaAnalisis sin garantía.');
		System.assertEquals(FSC_GarantiaAnalisisValidator.MENSAJE_GARANTIA_REQUERIDA, msg);

		thrown = false;
		msg = '';
		try {
			FSC_RlaAccionesController.marcarDocCompletaAnalisisConComentario(rla.Id, 'Reenvío');
		} catch (AuraHandledException e) {
			thrown = true;
			msg = e.getMessage();
		}
		System.assertEquals(true, thrown, 'Debe bloquear reenvío con comentario sin garantía.');
		System.assertEquals(FSC_GarantiaAnalisisValidator.MENSAJE_GARANTIA_REQUERIDA, msg);
	}

	@IsTest
	static void bloquearTransicionTriggerSinGarantiaOGarantiaSinClase() {
		Account acc = crearCuenta('TRG01');
		ResidentialLoanApplication rlaSinGarantia = crearSolicitud(acc.Id, 'TRG01', SUBESTADO_RECEPCION);
		ResidentialLoanApplication rlaGarantiaVacia = crearSolicitud(acc.Id, 'TRG02', SUBESTADO_RECEPCION);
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
			new ResidentialLoanApplication(Id = rlaGarantiaVacia.Id, FSC_Subestado__c = SUBESTADO_ANALISIS),
			false
		);
		Test.stopTest();

		System.assertEquals(false, srSubestado.isSuccess(), 'Debe bloquear cambio directo a Análisis de crédito sin garantía.');
		System.assert(srSubestado.getErrors()[0].getMessage().contains(FSC_GarantiaAnalisisValidator.MENSAJE_GARANTIA_REQUERIDA));

		System.assertEquals(false, srDocCompleta.isSuccess(), 'Debe bloquear FSC_Doc_Completa_Analisis__c = true en Recepción sin garantía.');
		System.assert(srDocCompleta.getErrors()[0].getMessage().contains(FSC_GarantiaAnalisisValidator.MENSAJE_GARANTIA_REQUERIDA));

		System.assertEquals(false, srVacia.isSuccess(), 'Debe bloquear si la garantía no tiene FSC_Clase_de_Garantia__c.');
		System.assert(srVacia.getErrors()[0].getMessage().contains(FSC_GarantiaAnalisisValidator.MENSAJE_GARANTIA_REQUERIDA));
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

		System.assertEquals(true, FSC_RlaAccionesController.tieneGarantiaParaAnalisis(solicitudes[0].Id));

		List<ResidentialLoanApplication> updates = new List<ResidentialLoanApplication>();
		for (ResidentialLoanApplication rla : solicitudes) {
			updates.add(new ResidentialLoanApplication(Id = rla.Id, FSC_Subestado__c = SUBESTADO_ANALISIS));
		}
		updates.add(new ResidentialLoanApplication(Id = rlaSinGarantia.Id, FSC_Subestado__c = SUBESTADO_ANALISIS));

		Test.startTest();
		List<Database.SaveResult> results = Database.update(updates, false);
		Test.stopTest();

		for (Integer i = 0; i < clases.size(); i++) {
			System.assertEquals(
				true,
				results[i].isSuccess(),
				'Debe permitir paso a Análisis de crédito con garantía ' + clases[i] + ': ' + results[i].getErrors()
			);
		}
		System.assertEquals(false, results[clases.size()].isSuccess(), 'En bulk debe bloquear únicamente la solicitud sin garantía.');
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

	@IsTest
	static void metodosManejanEntradasNulasOVacias() {
		System.assertEquals(false, FSC_GarantiaAnalisisValidator.tieneGarantiaValida(null));
		FSC_GarantiaAnalisisValidator.validarParaEnvioAnalisis(null);
		FSC_GarantiaAnalisisValidator.validarTransicionAnalisis(null, null);
		FSC_GarantiaAnalisisValidator.validarTransicionAnalisis(new List<ResidentialLoanApplication>(), new Map<Id, ResidentialLoanApplication>());
		System.assert(true);
	}
}
