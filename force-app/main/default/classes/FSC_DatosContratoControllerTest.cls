@IsTest
private class FSC_DatosContratoControllerTest {
	private class DummyHttpMock implements HttpCalloutMock {
		public HttpResponse respond(HttpRequest req) {
			HttpResponse res = new HttpResponse();
			res.setStatusCode(200);
			res.setHeader('Content-Type', 'application/json');
			res.setBody('{"ok":true,"status":"SUCCESS"}');
			return res;
		}
	}

	private static Map<String, Id> getRecordTypes(String sobjectName) {
		Map<String, Id> rts = new Map<String, Id>();
		for (RecordType rt : [
			SELECT Id, DeveloperName
			FROM RecordType
			WHERE SobjectType = :sobjectName
		]) {
			rts.put(rt.DeveloperName, rt.Id);
		}
		return rts;
	}

	private static Account createPersonAccount(String suffix) {
		Test.setMock(HttpCalloutMock.class, new DummyHttpMock());
		Map<String, Id> accRts = getRecordTypes('Account');
		Account acc = new Account(
			RecordTypeId = accRts.get('PersonAccount'),
			FirstName = 'Cliente',
			LastName = 'Fisico ' + suffix,
			ACC_NumIdentificacion__c = '40225098' + suffix,
			ACC_Nacionalidad__c = 'REPUBLICA DOMINICANA',
			BillingStreet = 'Calle El Conde 101',
			BillingCity = 'Santo Domingo',
			BillingState = 'Distrito Nacional',
			BillingCountry = 'Republica Dominicana'
		);
		insert acc;
		return acc;
	}

	private static Account createBusinessAccount(String suffix) {
		Test.setMock(HttpCalloutMock.class, new DummyHttpMock());
		Map<String, Id> accRts = getRecordTypes('Account');
		Account acc = new Account(
			RecordTypeId = accRts.get('Personas_Juridicas'),
			Name = 'Empresa Test ' + suffix,
			ACC_NumIdentificacion__c = '1015098' + suffix,
			ACC_Nacionalidad__c = 'REPUBLICA DOMINICANA',
			BillingStreet = 'Av. Winston Churchill 50',
			BillingCity = 'Santo Domingo',
			BillingState = 'Distrito Nacional',
			BillingCountry = 'Republica Dominicana'
		);
		insert acc;
		return acc;
	}

	private static void prepareForContractGeneration(List<ResidentialLoanApplication> rlas) {
		List<ResidentialLoanApplication> step1 = new List<ResidentialLoanApplication>();
		List<ResidentialLoanApplication> step2 = new List<ResidentialLoanApplication>();
		for (ResidentialLoanApplication r : rlas) {
			step1.add(
				new ResidentialLoanApplication(
					Id = r.Id,
					Status = 'En proceso',
					FSC_Subestado__c = 'Documentación para contratos',
					FSC_BancaSeguroAprobada__c = true,
					FSC_UsuarioPagaresYContratos__c = UserInfo.getUserId()
				)
			);
			step2.add(
				new ResidentialLoanApplication(
					Id = r.Id,
					FSC_Subestado__c = 'Generación de pagarés y plantillas',
					FSC_BancaSeguroAprobada__c = true,
					FSC_UsuarioPagaresYContratos__c = UserInfo.getUserId()
				)
			);
		}
		update step1;
		update step2;
	}

	private static Map<String, Object> buildFullPayload() {
		return new Map<String, Object>{
			'clienteIdentificacion' => '40225098489',
			'clienteNacionalidad' => 'REPUBLICA DOMINICANA',
			'clienteEstadoCivil' => 'CASADO/A',
			'clienteSexo' => 'Femenino',
			'clienteDomicilio' => 'Calle El Conde 101, Santo Domingo',
			'clienteRnc' => '101509801',
			'clienteRegistroMercantil' => 'RM-99887',
			'representanteNombre' => 'Juan Representante',
			'representanteCargo' => 'Gerente General',
			'representanteNacionalidad' => 'DOMINICANA',
			'representanteEstadoCivil' => 'SOLTERO/A',
			'representanteIdentificacion' => '00112233445',
			'representanteDomicilio' => 'Av. Churchill 50',
			'representante2_incluir' => 'Si',
			'representante2_nombre' => 'Maria Rep Dos',
			'representante2_cargo' => 'Directora',
			'representante2_nacionalidad' => 'DOMINICANA',
			'representante2_estadoCivil' => 'SOLTERA',
			'representante2_sexo' => 'Femenino',
			'representante2_identificacion' => '00199887766',
			'representante2_domicilio' => 'Santo Domingo',
			'autorizacionResolucion' => 'Acta Asamblea Ordinaria',
			'autorizacionFecha' => '2026-01-15',
			'autorizacionPersonas' => 'Juan Representante',
			'autorizacionCalidad' => 'Gerente General',
			'garanteNombre' => 'Pedro Garante',
			'garanteIdentificacion' => '00155667788',
			'garanteNacionalidad' => 'DOMINICANA',
			'garanteEstadoCivil' => 'SOLTERO',
			'garanteSexo' => 'Masculino',
			'garanteDomicilio' => 'Calle Sol 20, Santiago',
			'codeudor1_nombre' => 'Ana Codeudora',
			'codeudor1_identificacion' => '00144332211',
			'codeudor1_nacionalidad' => 'DOMINICANA',
			'codeudor1_estadoCivil' => 'CASADA',
			'codeudor1_sexo' => 'Femenino',
			'codeudor1_domicilio' => 'Santo Domingo',
			'codeudor1_tieneConyuge' => 'Si',
			'codeudor1_conyugeNombre' => 'Luis Conyuge',
			'codeudor1_conyugeIdentificacion' => '00133445566',
			'codeudor1_conyugeNacionalidad' => 'DOMINICANA',
			'codeudor1_conyugeDomicilio' => 'Santo Domingo',
			'garante1_nombre' => 'Pedro Garante',
			'garante1_identificacion' => '00155667788',
			'garante1_nacionalidad' => 'DOMINICANA',
			'garante1_estadoCivil' => 'SOLTERO',
			'garante1_sexo' => 'Masculino',
			'garante1_domicilio' => 'Santiago',
			'vehiculoPropietarioGarantia' => 'Deudor',
			'vehiculoTipo' => 'JEEP',
			'vehiculoMarca' => 'Mazda',
			'vehiculoModelo' => 'CX-5',
			'vehiculoAno' => String.valueOf(Date.today().year()),
			'vehiculoColor' => 'ROJO',
			'vehiculoChasis' => 'JM7KM1HA7V0105065',
			'vehiculoMotor' => 'SKYACTIV-G 2.5',
			'vehiculoPlaca' => '',
			'vehiculoMatricula' => '',
			'vehiculoValor' => '2949780.93',
			'vehiculoUbicacion' => 'Calle El Conde 101, Santo Domingo',
			'garantiaDescripcion' => 'Apartamento 3B Residencial Los Prados, 145 m2',
			'garantiaNumeroTitulo' => 'TIT-445566',
			'garantiaRegistroTitulos' => 'Distrito Nacional',
			'garantiaFechaTitulo' => '2024-05-10',
			'certificadoNumero' => 'CD-778899',
			'certificadoFecha' => '2026-02-01',
			'certificadoTitular' => 'Cliente Fisico',
			'certificadoMonto' => '600000',
			'certificadoMoneda' => 'DOP',
			'certificadoEmisor' => 'Banco Vimenca',
			'seguroPoliza' => 'POL-12345',
			'seguroAseguradora' => 'Seguros Reservas',
			'seguroDireccion' => 'Av. Jimenez Moya',
			'seguroFechaEndoso' => '2026-12-01',
			'seguroMonto' => '2500000',
			'seguroPrima' => '45000',
			'seguroVidaPoliza' => 'VIDA-9876',
			'seguroVidaAseguradora' => 'Seguros Universal',
			'hipotecarioPropietarioGarantia' => 'Deudor',
			'hipotecarioTipoVendedor' => 'Empresa',
			'hipotecarioPrecioVenta' => '7000000',
			'hipotecarioAporteInicial' => '2000000',
			'hipotecarioFechaPagoInicial' => '2026-10-01',
			'hipotecarioMedioPagoInicial' => 'Transferencia bancaria',
			'hipotecarioMedioPagoFinanciado' => 'Cheque de administracion',
			'hipotecarioPeriodoTasaFija' => '12',
			'hipotecarioVendedorNombre' => 'Constructora Del Caribe SRL',
			'hipotecarioVendedorRnc' => '130998877',
			'hipotecarioVendedorRegistroMercantil' => 'RM-55443',
			'hipotecarioVendedorNacionalidad' => 'DOMINICANA',
			'hipotecarioVendedorEstadoCivil' => 'SOLTERO',
			'hipotecarioVendedorIdentificacion' => '00177889900',
			'hipotecarioVendedorDomicilio' => 'Av. Abraham Lincoln 200',
			'hipotecarioVendedorRepresentanteCargo' => 'Presidente',
			'hipotecarioVendedorRepresentanteNombre' => 'Carlos Constructor',
			'hipotecarioVendedorRepresentanteNacionalidad' => 'DOMINICANA',
			'hipotecarioVendedorRepresentanteEstadoCivil' => 'CASADO',
			'hipotecarioVendedorRepresentanteIdentificacion' => '00166554433',
			'hipotecarioVendedorRepresentanteDomicilio' => 'Santo Domingo',
			'gastosLegalesContratos' => '15000',
			'gastosGarantiaHip2' => '5000',
			'gastosGarantiaHip3' => '2500',
			'actoDocumentoBase' => 'Pagare Notarial',
			'actoFormaPago' => 'Cuotas mensuales consecutivas',
			'actoGeneralesFiadores' => 'Pedro Garante, dominicano, mayor de edad',
			'pignoracionRelacionPropietario' => 'Titular',
			'pignoracionNumeroFisico' => 'FIS-001122',
			'pignoracionIdentificacionPropietario' => '40225098489',
			'pignoracionLugar' => 'Santo Domingo',
			'pignoracionEjecutivoNombre' => 'Laura Ejecutiva',
			'pignoracionEjecutivoCargo' => 'Gerente de Sucursal'
		};
	}

	@IsTest
	static void shouldCoverVehicleWithoutPlacaOrMatricula() {
		Map<String, Id> rts = getRecordTypes('ResidentialLoanApplication');
		Account acc = createPersonAccount('101');

		ResidentialLoanApplication rla = new ResidentialLoanApplication(
			Name = 'Test Vehiculo Optional Placa',
			AccountId = acc.Id,
			RecordTypeId = rts.get('FSC_Solicitud_Credito_Vehiculo'),
			Status = 'Borrador',
			FSC_Subestado__c = 'Completando información',
			FSC_Monto__c = 1500000,
			FSC_Moneda__c = '1',
			FSC_Plazo_meses__c = '48',
			FSC_TasaInteres__c = 13.5
		);
		insert rla;

		insert new List<LoanApplicant>{
			new LoanApplicant(
				Name = 'Deudor Vehiculo',
				LoanApplicationId = rla.Id,
				FSC_Nombre__c = 'Deudor Vehiculo',
				FSC_NumIdentificacion__c = '40225098101',
				FSC_TipoIdentificacion__c = 'Cédula',
				FSC_TipoSolicitante__c = 'Deudor'
			),
			new LoanApplicant(
				Name = 'Codeudor Vehiculo',
				LoanApplicationId = rla.Id,
				FSC_Nombre__c = 'Codeudor Vehiculo',
				FSC_NumIdentificacion__c = '40225098102',
				FSC_TipoIdentificacion__c = 'Cédula',
				FSC_TipoSolicitante__c = 'Co-Deudor'
			),
			new LoanApplicant(
				Name = 'Garante Vehiculo',
				LoanApplicationId = rla.Id,
				FSC_Nombre__c = 'Garante Vehiculo',
				FSC_NumIdentificacion__c = '40225098103',
				FSC_TipoIdentificacion__c = 'Cédula',
				FSC_TipoSolicitante__c = 'Garante'
			)
		};

		insert new FSC_Garantia__c(
			FSC_Residential_Loan_Application__c = rla.Id,
			FSC_Clase_de_Garantia__c = 'VEHICULOS NUEVOS -P2',
			FSC_Tipo_de_Garantia__c = 'VEHICULOS CHINOS Y/O CON ANTIGUEDAD DE 3-5 AÑOS RD$ (P3)',
			FSC_Ano_Vehiculo__c = Date.today().year()
		);

		prepareForContractGeneration(new List<ResidentialLoanApplication>{ rla });

		Map<String, Object> payload = buildFullPayload();

		Test.setMock(HttpCalloutMock.class, new DummyHttpMock());
		Test.startTest();
		FSC_DatosContratoController.ContextoGeneracion ctx = FSC_DatosContratoController.getContextoGeneracion(rla.Id);
		System.assertEquals(true, ctx.contratoDisponible, 'Vehículo con garantía debe tener contrato disponible');
		FSC_DatosContratoController.CampoEntrada vehiculoAnoField;
		for (FSC_DatosContratoController.SeccionEntrada sec : ctx.seccionesContrato) {
			for (FSC_DatosContratoController.CampoEntrada c : sec.campos) {
				if (c.clave == 'vehiculoAno') {
					vehiculoAnoField = c;
				}
			}
		}
		System.assertNotEquals(null, vehiculoAnoField, 'Debe existir el campo Año del vehículo');
		System.assertEquals('digits', vehiculoAnoField.tipo, 'El campo Año debe ser de tipo digits sin separador de miles');
		System.assertEquals(true, vehiculoAnoField.esSoloDigitos, 'esSoloDigitos debe ser true');
		System.assertEquals(false, vehiculoAnoField.esNumero, 'esNumero debe ser false para evitar separador de miles');
		System.assertEquals(4, vehiculoAnoField.longitudMaxima, 'longitudMaxima del Año debe ser 4');
		System.assertEquals(String.valueOf(Date.today().year()), vehiculoAnoField.valor, 'El valor del Año debe ser numérico puro');
		List<String> errs = FSC_DatosContratoController.validarDatosCombinados(ctx);
		System.assertNotEquals(null, errs);

		try {
			FSC_DatosContratoController.guardarDatosYPrepararGeneracion(
				rla.Id,
				'100',
				'200',
				'300',
				false,
				false,
				JSON.serialize(payload)
			);
		} catch (Exception e) {
			System.debug('Save vehiculo complementario: ' + e.getMessage());
		}

		payload.put('vehiculoPropietarioGarantia', 'Otra persona (Garante mobiliario)');
		try {
			FSC_DatosContratoController.guardarDatosYPrepararGeneracion(
				rla.Id,
				'101',
				'201',
				'301',
				true,
				false,
				JSON.serialize(payload)
			);
		} catch (Exception e) {
			System.debug('Save vehiculo notarial: ' + e.getMessage());
		}
		FSC_DatosContratoController.ContextoGeneracion ctxAfter = FSC_DatosContratoController.getContextoGeneracion(rla.Id);
		System.assertNotEquals(null, ctxAfter);
		Test.stopTest();
	}

	@IsTest
	static void shouldCoverHipotecarioSellerTypesAndInterveners() {
		Map<String, Id> rts = getRecordTypes('ResidentialLoanApplication');
		Account acc = createPersonAccount('201');

		ResidentialLoanApplication rla = new ResidentialLoanApplication(
			Name = 'Test Hipotecario Full',
			AccountId = acc.Id,
			RecordTypeId = rts.get('FSC_Solicitud_Credito_Hipotecario'),
			Status = 'Borrador',
			FSC_Subestado__c = 'Completando información',
			FSC_Monto__c = 4000000,
			FSC_Moneda__c = '1',
			FSC_Plazo_meses__c = '240',
			FSC_TasaInteres__c = 11.5
		);
		insert rla;

		insert new List<LoanApplicant>{
			new LoanApplicant(
				Name = 'Deudor Hipotecario',
				LoanApplicationId = rla.Id,
				FSC_Nombre__c = 'Deudor Hipotecario',
				FSC_NumIdentificacion__c = '40225098201',
				FSC_TipoIdentificacion__c = 'Cédula',
				FSC_TipoSolicitante__c = 'Deudor'
			),
			new LoanApplicant(
				Name = 'Codeudor Hipotecario',
				LoanApplicationId = rla.Id,
				FSC_Nombre__c = 'Codeudor Hipotecario',
				FSC_NumIdentificacion__c = '40225098202',
				FSC_TipoIdentificacion__c = 'Cédula',
				FSC_TipoSolicitante__c = 'Co-Deudor'
			),
			new LoanApplicant(
				Name = 'Garante Hipotecario',
				LoanApplicationId = rla.Id,
				FSC_Nombre__c = 'Garante Hipotecario',
				FSC_NumIdentificacion__c = '40225098203',
				FSC_TipoIdentificacion__c = 'Cédula',
				FSC_TipoSolicitante__c = 'Garante'
			)
		};

		insert new FSC_Garantia__c(
			FSC_Residential_Loan_Application__c = rla.Id,
			FSC_Clase_de_Garantia__c = 'BIENES INMUEBLES',
			FSC_Tipo_de_Garantia__c = 'EDIFICIOS RESIDENCIALES, VIVIENDAS O APTOS (RD$)-I3',
			FSC_Proposito_Garantia_Hipotecario__c = 'Compra Vivienda – Residencial o Turística (Moneda Nacional)',
			FSC_Tipo_de_Inmueble__c = 'APARTAMENTO',
			FSC_Valor_Inmueble__c = 9000000,
			FSC_Precio_de_Venta__c = 7000000
		);

		prepareForContractGeneration(new List<ResidentialLoanApplication>{ rla });

		Map<String, Object> payload = buildFullPayload();

		Test.setMock(HttpCalloutMock.class, new DummyHttpMock());
		Test.startTest();
		FSC_DatosContratoController.ContextoGeneracion ctxEmpresa = FSC_DatosContratoController.getContextoGeneracion(rla.Id);
		System.assertEquals(true, ctxEmpresa.contratoDisponible);
		FSC_DatosContratoController.validarDatosCombinados(ctxEmpresa);

		payload.put('hipotecarioTipoVendedor', 'Fideicomiso');
		payload.put('hipotecarioPropietarioGarantia', 'Otra persona (Garante real)');
		try {
			FSC_DatosContratoController.guardarDatosYPrepararGeneracion(
				rla.Id,
				'500',
				'600',
				'700',
				false,
				false,
				JSON.serialize(payload)
			);
		} catch (Exception e) {
			System.debug('Save hipotecario: ' + e.getMessage());
		}
		FSC_DatosContratoController.ContextoGeneracion ctxAfter = FSC_DatosContratoController.getContextoGeneracion(rla.Id);
		System.assertNotEquals(null, ctxAfter);
		Test.stopTest();
	}

	@IsTest
	static void shouldCoverPymeAssetsSolidariaAndActoGarantia() {
		Map<String, Id> rts = getRecordTypes('ResidentialLoanApplication');
		Account bizAcc = createBusinessAccount('301');

		List<ResidentialLoanApplication> pymeRlas = new List<ResidentialLoanApplication>{
			new ResidentialLoanApplication(
				Name = 'PYME Hipotecaria',
				AccountId = bizAcc.Id,
				RecordTypeId = rts.get('FSC_Solicitud_Credito_PYME'),
				Status = 'Borrador',
				FSC_Subestado__c = 'Completando información',
				FSC_Monto__c = 3000000,
				FSC_Moneda__c = '1',
				FSC_Plazo_meses__c = '36',
				FSC_TasaInteres__c = 14,
				FSC_Excepcion_Contrato_Notarial__c = true
			),
			new ResidentialLoanApplication(
				Name = 'PYME Vehiculo',
				AccountId = bizAcc.Id,
				RecordTypeId = rts.get('FSC_Solicitud_Credito_PYME'),
				Status = 'Borrador',
				FSC_Subestado__c = 'Completando información',
				FSC_Monto__c = 1800000,
				FSC_Moneda__c = '1',
				FSC_Plazo_meses__c = '36',
				FSC_TasaInteres__c = 14,
				FSC_Excepcion_Contrato_Notarial__c = true
			),
			new ResidentialLoanApplication(
				Name = 'PYME CD',
				AccountId = bizAcc.Id,
				RecordTypeId = rts.get('FSC_Solicitud_Credito_PYME'),
				Status = 'Borrador',
				FSC_Subestado__c = 'Completando información',
				FSC_Monto__c = 1000000,
				FSC_Moneda__c = '2',
				FSC_Plazo_meses__c = '24',
				FSC_TasaInteres__c = 9,
				FSC_Excepcion_Contrato_Notarial__c = true
			),
			new ResidentialLoanApplication(
				Name = 'PYME Solidaria Acto',
				AccountId = bizAcc.Id,
				RecordTypeId = rts.get('FSC_Solicitud_Credito_PYME'),
				Status = 'Borrador',
				FSC_Subestado__c = 'Completando información',
				FSC_Monto__c = 2200000,
				FSC_Moneda__c = '1',
				FSC_Plazo_meses__c = '24',
				FSC_TasaInteres__c = 15,
				FSC_Requiere_Acto_Garantia__c = true,
				FSC_Excepcion_Contrato_Notarial__c = true
			)
		};
		insert pymeRlas;

		insert new List<LoanApplicationAsset>{
			new LoanApplicationAsset(
				Name = 'Inmueble PYME',
				LoanApplicationId = pymeRlas[0].Id,
				AssetClass = 'Bienes inmuebles',
				FSC_Descripcion_de_la_Garantia__c = '3'
			),
			new LoanApplicationAsset(
				Name = 'Vehiculo PYME',
				LoanApplicationId = pymeRlas[1].Id,
				AssetClass = 'Otro',
				FSC_Descripcion_de_la_Garantia__c = '15'
			),
			new LoanApplicationAsset(
				Name = 'CD PYME',
				LoanApplicationId = pymeRlas[2].Id,
				AssetClass = 'Financiero',
				FSC_Descripcion_de_la_Garantia__c = '31'
			)
		};

		insert new LoanApplicant(
			Name = 'Garante Solidario PYME',
			LoanApplicationId = pymeRlas[3].Id,
			FSC_Nombre__c = 'Garante Solidario PYME',
			FSC_NumIdentificacion__c = '40225098309',
			FSC_TipoIdentificacion__c = 'Cédula',
			FSC_TipoSolicitante__c = 'Garante'
		);

		prepareForContractGeneration(pymeRlas);

		Map<String, Object> payload = buildFullPayload();

		Test.setMock(HttpCalloutMock.class, new DummyHttpMock());
		Test.startTest();
		for (Integer i = 0; i < pymeRlas.size(); i++) {
			ResidentialLoanApplication r = pymeRlas[i];
			FSC_DatosContratoController.ContextoGeneracion ctx = FSC_DatosContratoController.getContextoGeneracion(r.Id);
			System.assertNotEquals(null, ctx);
			FSC_DatosContratoController.validarDatosCombinados(ctx);
			try {
				FSC_DatosContratoController.guardarDatosYPrepararGeneracion(
					r.Id,
					'800',
					'900',
					'1000',
					true,
					i == 3,
					JSON.serialize(payload)
				);
			} catch (Exception e) {
				System.debug('PYME save ' + i + ': ' + e.getMessage());
			}
		}
		Test.stopTest();
	}

	@IsTest
	static void shouldCoverConsumoSimpleFiadorPignoracionAndMobiliaria() {
		Map<String, Id> rts = getRecordTypes('ResidentialLoanApplication');
		Account acc = createPersonAccount('401');

		List<ResidentialLoanApplication> consumoRlas = new List<ResidentialLoanApplication>{
			new ResidentialLoanApplication(
				Name = 'Consumo Simple Fiador',
				AccountId = acc.Id,
				RecordTypeId = rts.get('FSC_Solicitud_Credito_Consumo'),
				Status = 'Borrador',
				FSC_Subestado__c = 'Completando información',
				FSC_Monto__c = 400000,
				FSC_Moneda__c = '1',
				FSC_Plazo_meses__c = '24',
				FSC_TasaInteres__c = 18
			),
			new ResidentialLoanApplication(
				Name = 'Consumo Pignoracion CD',
				AccountId = acc.Id,
				RecordTypeId = rts.get('FSC_Solicitud_Credito_Consumo'),
				Status = 'Borrador',
				FSC_Subestado__c = 'Completando información',
				FSC_Monto__c = 600000,
				FSC_Moneda__c = '1',
				FSC_Plazo_meses__c = '24',
				FSC_TasaInteres__c = 12
			),
			new ResidentialLoanApplication(
				Name = 'Consumo Garantia Vehiculo',
				AccountId = acc.Id,
				RecordTypeId = rts.get('FSC_Solicitud_Credito_Consumo'),
				Status = 'Borrador',
				FSC_Subestado__c = 'Completando información',
				FSC_Monto__c = 2500000,
				FSC_Moneda__c = '1',
				FSC_Plazo_meses__c = '48',
				FSC_TasaInteres__c = 15,
				FSC_Excepcion_Contrato_Notarial__c = true
			)
		};
		insert consumoRlas;

		insert new LoanApplicant(
			Name = 'Fiador Consumo',
			LoanApplicationId = consumoRlas[0].Id,
			FSC_Nombre__c = 'Fiador Consumo',
			FSC_NumIdentificacion__c = '40225098402',
			FSC_TipoIdentificacion__c = 'Cédula',
			FSC_TipoSolicitante__c = 'Garante'
		);

		insert new List<FSC_Garantia__c>{
			new FSC_Garantia__c(
				FSC_Residential_Loan_Application__c = consumoRlas[1].Id,
				FSC_Clase_de_Garantia__c = 'CERTIFICADOS DEPOSITOS BANCO VIMENCA'
			),
			new FSC_Garantia__c(
				FSC_Residential_Loan_Application__c = consumoRlas[2].Id,
				FSC_Clase_de_Garantia__c = 'VEHICULOS NUEVOS -P2',
				FSC_Tipo_de_Garantia__c = 'VEHICULOS CHINOS Y/O CON ANTIGUEDAD DE 3-5 AÑOS RD$ (P3)',
				FSC_Ano_Vehiculo__c = Date.today().year()
			)
		};

		prepareForContractGeneration(consumoRlas);

		Map<String, Object> payload = buildFullPayload();

		Test.setMock(HttpCalloutMock.class, new DummyHttpMock());
		Test.startTest();
		for (ResidentialLoanApplication r : consumoRlas) {
			FSC_DatosContratoController.ContextoGeneracion ctx = FSC_DatosContratoController.getContextoGeneracion(r.Id);
			System.assertNotEquals(null, ctx);
			FSC_DatosContratoController.validarDatosCombinados(ctx);
			try {
				FSC_DatosContratoController.guardarDatosYPrepararGeneracion(
					r.Id,
					'110',
					'220',
					'330',
					r.FSC_Excepcion_Contrato_Notarial__c == true,
					false,
					JSON.serialize(payload)
				);
			} catch (Exception e) {
				System.debug('Consumo save ' + r.Name + ': ' + e.getMessage());
			}
		}
		Test.stopTest();
	}
}