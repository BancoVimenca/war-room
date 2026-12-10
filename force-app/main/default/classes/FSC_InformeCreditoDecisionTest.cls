/**
 * Pruebas unitarias para la decisión (rechazo/aprobación) y generación de datos
 * de los Informes de Crédito (Consumo, Vehículo, Hipotecario y PYME) - SOL-0474.
 */
@IsTest
private with sharing class FSC_InformeCreditoDecisionTest {
	private static final String TIPO_CONSUMO = 'FSC_Solicitud_Credito_Consumo';
	private static final String TIPO_VEHICULO = 'FSC_Solicitud_Credito_Vehiculo';
	private static final String TIPO_HIPOTECARIO = 'FSC_Solicitud_Credito_Hipotecario';
	private static final String TIPO_PYME = 'FSC_Solicitud_Credito_PYME';
	private static final String ESTADO_BORRADOR = 'Borrador';
	private static final String SUBESTADO_COMPLETANDO = 'Completando información';

	static void asignarPermisosAdministrador() {
		System.runAs(new User(Id = UserInfo.getUserId())) {
			PermissionSet permiso = [SELECT Id FROM PermissionSet WHERE Name = 'FSC_PS_Administrador' LIMIT 1];
			if ([SELECT COUNT() FROM PermissionSetAssignment WHERE AssigneeId = :UserInfo.getUserId() AND PermissionSetId = :permiso.Id] == 0) {
				insert new PermissionSetAssignment(AssigneeId = UserInfo.getUserId(), PermissionSetId = permiso.Id);
			}
		}
	}

	@TestSetup
	static void prepararDatos() {
		asignarPermisosAdministrador();
		FSC_FabricaDatosDocumentosAnalisisTest.crearDatosBase();
		Account cuenta = FSC_FabricaDatosDocumentosAnalisisTest.obtenerCuentaBase();
		cuenta.ACC_Nacionalidad__c = 'REPUBLICA DOMINICANA';
		cuenta.ACC_Posee_Otra_Nacionalidad__c = false;
		update cuenta;
	}

	@IsTest
	static void shouldMarkRejectedAndSetDate_WhenConsumoIsRejected() {
		Account cuenta = FSC_FabricaDatosDocumentosAnalisisTest.obtenerCuentaBase();
		ResidentialLoanApplication solicitud = FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_CONSUMO,
			ESTADO_BORRADOR,
			SUBESTADO_COMPLETANDO,
			150000,
			true
		);
		update new ResidentialLoanApplication(
			Id = solicitud.Id,
			Status = 'Cerrada Perdida',
			FSC_Subestado__c = 'Rechazado por análisis',
			FSC_FechaYHoraAprobacionComite__c = null,
			FSC_FechaAprobacion__c = null,
			FSC_FechaAprobacionCredito__c = null,
			FSC_MontoAprobado__c = null
		);
		update new ResidentialLoanApplication(
			Id = solicitud.Id,
			FSC_FechaCierrePerdida__c = Datetime.newInstance(2026, 12, 8, 15, 50, 0)
		);

		ResidentialLoanApplication rechazadaComite = FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_CONSUMO,
			ESTADO_BORRADOR,
			SUBESTADO_COMPLETANDO,
			150000,
			true
		);
		update new ResidentialLoanApplication(
			Id = rechazadaComite.Id,
			FSC_DecisionComite__c = 'Rechazada',
			FSC_FechaCierrePerdida__c = null,
			FSC_FechaAprobacion__c = null,
			FSC_MontoAprobado__c = null
		);

		Test.startTest();
		Map<String, Object> datos = FSC_ControladorDocumentosAnalisisCredito.construirDatos(
			solicitud.Id,
			FSC_ColaGeneracionDocumentosAnalisis.DOCUMENTO_INFORME
		);
		PageReference pagina = Page.FSC_InformeCreditoAnalisisPDF;
		pagina.getParameters().put('id', solicitud.Id);
		Test.setCurrentPage(pagina);
		FSC_ControladorDocumentosAnalisisCredito controladorVf = new FSC_ControladorDocumentosAnalisisCredito();

		Map<String, Object> datosComite = FSC_ControladorDocumentosAnalisisCredito.construirDatos(
			rechazadaComite.Id,
			FSC_ColaGeneracionDocumentosAnalisis.DOCUMENTO_INFORME
		);
		Assert.isNull(FSC_ConsultaDocumentosAnalisisCredito.seleccionarUltimaDecisionProceso(null), 'Id nulo debe retornar null.');
		Assert.isNull(FSC_ConsultaDocumentosAnalisisCredito.seleccionarUltimaDecisionProceso(solicitud.Id), 'Sin ProcessInstance debe retornar null.');
		Test.stopTest();

		Assert.areEqual(true, datos.get('esRechazada'), 'Debe marcar esRechazada = true en rechazo por análisis.');
		Assert.areEqual('08/12/2026', datos.get('fechaAprobacion'), 'Debe mostrar la fecha de cierre perdida en dd/MM/yyyy.');
		Assert.areEqual('', datos.get('montoAprobado'), 'montoAprobado debe quedar vacío para preservar formato MONEY del editor.');

		Assert.areEqual(true, controladorVf.datos.esRechazada, 'El constructor VF debe marcar esRechazada = true.');
		Assert.areEqual('08/12/2026', controladorVf.datos.fechaAprobacion, 'El constructor VF debe mostrar la fecha de rechazo.');
		Assert.areEqual('', controladorVf.datos.montoAprobado, 'El constructor VF debe mantener montoAprobado vacío.');

		Assert.areEqual(true, datosComite.get('esRechazada'), 'FSC_DecisionComite__c = Rechazada debe marcar esRechazada = true.');
		Assert.isFalse(String.isBlank((String) datosComite.get('fechaAprobacion')), 'Sin fecha de cierre perdida debe usar LastModifiedDate.');
	}

	@IsTest
	static void shouldShowApprovalDateAndAmount_AndBlankWhenInProgress() {
		Account cuenta = FSC_FabricaDatosDocumentosAnalisisTest.obtenerCuentaBase();
		ResidentialLoanApplication enProceso = FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_CONSUMO,
			ESTADO_BORRADOR,
			SUBESTADO_COMPLETANDO,
			150000,
			true
		);
		update new ResidentialLoanApplication(
			Id = enProceso.Id,
			FSC_FechaAprobacion__c = null,
			FSC_FechaYHoraAprobacionComite__c = null,
			FSC_FechaAprobacionCredito__c = null,
			FSC_MontoAprobado__c = null
		);

		ResidentialLoanApplication aprobadaComite = FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_CONSUMO,
			ESTADO_BORRADOR,
			SUBESTADO_COMPLETANDO,
			200000,
			true
		);
		update new ResidentialLoanApplication(
			Id = aprobadaComite.Id,
			FSC_FechaYHoraAprobacionComite__c = Datetime.newInstance(2026, 12, 8, 14, 0, 0),
			FSC_MontoAprobado__c = 180000
		);

		ResidentialLoanApplication aprobadaCredito = FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_CONSUMO,
			ESTADO_BORRADOR,
			SUBESTADO_COMPLETANDO,
			100000,
			true
		);
		update new ResidentialLoanApplication(
			Id = aprobadaCredito.Id,
			FSC_FechaYHoraAprobacionComite__c = null,
			FSC_FechaAprobacionCredito__c = Datetime.newInstance(2026, 12, 7, 11, 0, 0),
			FSC_MontoAprobado__c = 100000
		);

		Test.startTest();
		Map<String, Object> datosEnProceso = FSC_ControladorDocumentosAnalisisCredito.construirDatos(
			enProceso.Id,
			FSC_ColaGeneracionDocumentosAnalisis.DOCUMENTO_INFORME
		);
		Map<String, Object> datosAprobada = FSC_ControladorDocumentosAnalisisCredito.construirDatos(
			aprobadaComite.Id,
			FSC_ColaGeneracionDocumentosAnalisis.DOCUMENTO_INFORME
		);
		Map<String, Object> datosAprobadaCredito = FSC_ControladorDocumentosAnalisisCredito.construirDatos(
			aprobadaCredito.Id,
			FSC_ColaGeneracionDocumentosAnalisis.DOCUMENTO_INFORME
		);
		Test.stopTest();

		Assert.areEqual(false, datosEnProceso.get('esRechazada'), 'Solicitud sin rechazo no debe marcar esRechazada.');
		Assert.areEqual('', datosEnProceso.get('fechaAprobacion'), 'Sin fecha de aprobación debe quedar vacío.');
		Assert.areEqual('', datosEnProceso.get('montoAprobado'), 'Sin monto aprobado debe quedar vacío.');

		Assert.areEqual(false, datosAprobada.get('esRechazada'), 'Solicitud aprobada no debe marcar esRechazada.');
		Assert.areEqual('08/12/2026', datosAprobada.get('fechaAprobacion'), 'Debe mostrar la fecha de aprobación de comité.');
		Assert.areEqual('RD$ ' + Decimal.valueOf(180000).setScale(2).format(), datosAprobada.get('montoAprobado'), 'Debe formatear el monto aprobado.');

		Assert.areEqual('07/12/2026', datosAprobadaCredito.get('fechaAprobacion'), 'Debe usar FSC_FechaAprobacionCredito__c como fallback.');
	}

	@IsTest
	static void shouldBuildFullInformeAndCapacidadPago_ForHipotecarioAndVehiculoUsd() {
		Account cuenta = FSC_FabricaDatosDocumentosAnalisisTest.obtenerCuentaBase();
		ResidentialLoanApplication hipotecario = FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_HIPOTECARIO,
			ESTADO_BORRADOR,
			SUBESTADO_COMPLETANDO,
			1200000,
			true
		);
		update new ResidentialLoanApplication(
			Id = hipotecario.Id,
			FSC_RequiereContratoPagareNotarial__c = false,
			FSC_DeudaTCBuroDOP__c = 50000,
			FSC_DeudaPrestamoBuroDOP__c = 120000,
			FSC_CuotaTCBuroDOP__c = 4000,
			FSC_CuotaPrestamoBuroDOP__c = 6000
		);

		LoanApplicant deudor = new LoanApplicant(
			LoanApplicationId = hipotecario.Id,
			Name = 'Deudor Hipotecario',
			FSC_TipoSolicitante__c = 'Deudor',
			FSC_TipoIdentificacion__c = 'Cédula',
			FSC_Nombre__c = 'Juan',
			FSC_PrimerApellido__c = 'Perez',
			FSC_SegundoApellido__c = 'Lopez',
			FSC_NumIdentificacion__c = '00112345678',
			FSC_FechaNacimiento__c = Date.newInstance(1990, 5, 10),
			FSC_TiempoLaborando__c = Date.today().addMonths(-26),
			FSC_IngresosMensuales__c = 90000,
			FSC_OtrosIngresos__c = 10000,
			FSC_LugarFondeLabora__c = 'Empresa Demo'
		);
		LoanApplicant garante = new LoanApplicant(
			LoanApplicationId = hipotecario.Id,
			Name = 'Garante Hipotecario',
			FSC_TipoSolicitante__c = 'Garante',
			FSC_TipoIdentificacion__c = 'Cédula',
			FSC_NumIdentificacion__c = '00112345679',
			FSC_Nombre__c = 'Ana',
			FSC_PrimerApellido__c = 'Gomez'
		);
		insert new List<LoanApplicant>{ deudor, garante };

		insert new LoanApplicantEmployment(
			LoanApplicationId = hipotecario.Id,
			LoanApplicantId = deudor.Id,
			Name = 'Empleo Principal',
			EmployerName = 'Empresa Demo',
			JobTitle = 'Gerente',
			CurrentJobYearCount = 3,
			CurrentJobAdditionalMonthCount = 4
		);
		insert new List<LoanApplicantIncome>{
			new LoanApplicantIncome(LoanApplicationId = hipotecario.Id, LoanApplicantId = deudor.Id, Name = 'Salario', IncomeSourceType = 'Salario', MonthlyIncomeAmount = 90000),
			new LoanApplicantIncome(LoanApplicationId = hipotecario.Id, LoanApplicantId = deudor.Id, Name = 'Alquiler', IncomeSourceType = 'Alquiler', MonthlyIncomeAmount = 15000),
			new LoanApplicantIncome(LoanApplicationId = hipotecario.Id, LoanApplicantId = deudor.Id, Name = 'Inversion', IncomeSourceType = 'Inversion', MonthlyIncomeAmount = 5000),
			new LoanApplicantIncome(LoanApplicationId = hipotecario.Id, LoanApplicantId = deudor.Id, Name = 'Negocio', IncomeSourceType = 'Negocio', MonthlyIncomeAmount = 10000),
			new LoanApplicantIncome(LoanApplicationId = hipotecario.Id, LoanApplicantId = deudor.Id, Name = 'Otros', IncomeSourceType = 'Otros', MonthlyIncomeAmount = 2000),
			new LoanApplicantIncome(LoanApplicationId = hipotecario.Id, LoanApplicantId = deudor.Id, Name = 'EEFF', IncomeSourceType = 'Estado Financiero', MonthlyIncomeAmount = 8000)
		};
		insert new List<LoanApplicationLiability>{
			new LoanApplicationLiability(LoanApplicationId = hipotecario.Id, Name = 'Tarjeta', AccountType = 'Tarjeta de Crédito', UnpaidBalanceAmount = 25000, MonthlyPaymentAmount = 2000, ShouldBePaidInFull = true),
			new LoanApplicationLiability(LoanApplicationId = hipotecario.Id, Name = 'Prestamo', AccountType = 'Préstamo', UnpaidBalanceAmount = 100000, MonthlyPaymentAmount = 5000, ShouldBePaidInFull = false)
		};
		insert new LoanApplicationAsset(LoanApplicationId = hipotecario.Id, Name = 'Inmueble', CashOrMarketValue = 2500000);
		insert new FSC_Garantia__c(
			FSC_Residential_Loan_Application__c = hipotecario.Id,
			FSC_Clase_de_Garantia__c = 'Hipotecaria',
			FSC_Tipo_de_Garantia__c = 'Apartamento',
			FSC_Ubicacion__c = 'Santo Domingo',
			FSC_Metros_Cuadrados_de_Construccion__c = 120,
			FSC_EsTasadorExterno__c = true,
			FSC_NombreTasadorExterno__c = 'Tasador Externo',
			FSC_Fecha_Tasacion__c = Date.today().addDays(-10),
			FSC_Valor_Tasado__c = 2500000,
			FSC_Precio_de_Venta__c = 2400000,
			FSC_Monto_Inicial_Avance_Pagado__c = 400000
		);
		insert new FSC_Excepcion__c(
			FSC_Solicitud_Prestamo__c = hipotecario.Id,
			FSC_Tipo__c = 'Política',
			FSC_Detalle__c = 'Detalle prueba',
			FSC_Motivo__c = 'Motivo prueba',
			FSC_Condicion__c = 'Condición prueba',
			FSC_Estado__c = 'Aprobada'
		);
		FSC_SolicitudDeCreditoYChecklistDeDocs__c checkDoc = new FSC_SolicitudDeCreditoYChecklistDeDocs__c(
			FSC_SolicitudDeCredito__c = hipotecario.Id,
			FSC_NoAplica__c = false
		);
		insert checkDoc;
		insert new ContentVersion(
			Title = 'Carta laboral firmada',
			PathOnClient = 'carta.pdf',
			VersionData = Blob.valueOf('PDF'),
			FirstPublishLocationId = checkDoc.Id
		);
		insert new ContentVersion(
			Title = 'Capacidad de Pago - ' + hipotecario.Name,
			PathOnClient = 'capacidad.pdf',
			VersionData = Blob.valueOf('PDF'),
			FirstPublishLocationId = hipotecario.Id,
			FSC_DatosEditadosAnalisis__c = '{"totalActivos":"RD$ 2,500,000.00","totalPasivos":"RD$ 125,000.00","totalesPesos":{"totalIngresos":"RD$ 130,000.00","totalPagosCreditos":"RD$ 17,000.00","totalPagos":"RD$ 32,000.00"}}'
		);

		ResidentialLoanApplication vehiculo = FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_VEHICULO,
			ESTADO_BORRADOR,
			SUBESTADO_COMPLETANDO,
			25000,
			true
		);
		update new ResidentialLoanApplication(
			Id = vehiculo.Id,
			FSC_DeudaTCBuroUSD__c = 1000,
			FSC_DeudaPrestamoBuroUSD__c = 5000,
			FSC_CuotaPrestamoBuroUSD__c = 300
		);

		Test.startTest();
		Map<String, Object> informeHipo = FSC_ControladorDocumentosAnalisisCredito.construirDatos(
			hipotecario.Id,
			FSC_ColaGeneracionDocumentosAnalisis.DOCUMENTO_INFORME
		);
		Map<String, Object> capacidadHipo = FSC_ControladorDocumentosAnalisisCredito.construirDatos(
			hipotecario.Id,
			FSC_ColaGeneracionDocumentosAnalisis.DOCUMENTO_CAPACIDAD
		);
		Map<String, Object> informeVehUsd = FSC_ControladorDocumentosAnalisisCredito.construirDatos(
			vehiculo.Id,
			FSC_ColaGeneracionDocumentosAnalisis.DOCUMENTO_INFORME
		);
		PageReference capPage = Page.FSC_CapacidadPagoPDF;
		capPage.getParameters().put('id', hipotecario.Id);
		Test.setCurrentPage(capPage);
		FSC_ControladorDocumentosAnalisisCredito capCtrl = new FSC_ControladorDocumentosAnalisisCredito();
		Test.stopTest();

		Assert.areEqual(true, informeHipo.get('esHipotecario'), 'Debe identificar crédito hipotecario.');
		Assert.areEqual(true, informeVehUsd.get('esVehiculo'), 'Debe identificar crédito vehicular.');
		Assert.isFalse(String.isBlank((String) capacidadHipo.get('patrimonio')), 'Debe recalcular patrimonio con ajustes guardados.');
		Assert.isFalse(String.isBlank(capCtrl.datos.cargaFinanciera), 'Debe recalcular carga financiera en capacidad de pago.');
	}

	@IsTest
	static void shouldBuildFullPymeReport_ForRejectedApprovedAndConditional() {
		Account cuenta = FSC_FabricaDatosDocumentosAnalisisTest.obtenerCuentaBase();
		ResidentialLoanApplication pymeRechazada = FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_PYME,
			ESTADO_BORRADOR,
			SUBESTADO_COMPLETANDO,
			500000,
			true
		);
		update new ResidentialLoanApplication(
			Id = pymeRechazada.Id,
			Status = 'Cerrada Perdida',
			FSC_Subestado__c = 'Rechazado por análisis',
			FSC_FechaAprobacion__c = null,
			FSC_FechaYHoraAprobacionComite__c = null,
			FSC_InstanciaAprobacion__c = 'Analista + Subgerente o Gerente',
			FSC_VentasSalario__c = 400000,
			FSC_Capital__c = 1000000,
			FSC_DiaEstadoSituacion__c = 31,
			FSC_MesEstadoSituacion__c = 'Diciembre',
			FSC_AnoEstadoSituacion__c = 2025
		);
		update new ResidentialLoanApplication(
			Id = pymeRechazada.Id,
			FSC_FechaCierrePerdida__c = Datetime.newInstance(2026, 12, 8, 15, 50, 0)
		);

		LoanApplicant deudorPyme = new LoanApplicant(
			LoanApplicationId = pymeRechazada.Id,
			Name = 'Deudor Pyme',
			FSC_TipoSolicitante__c = 'Deudor',
			FSC_TipoIdentificacion__c = 'Cédula',
			FSC_Nombre__c = 'Carlos',
			FSC_PrimerApellido__c = 'Mendez',
			FSC_NumIdentificacion__c = '00199999999'
		);
		insert deudorPyme;
		insert new FSC_Garantia__c(
			FSC_Residential_Loan_Application__c = pymeRechazada.Id,
			FSC_Clase_de_Garantia__c = 'PRENDARIA',
			FSC_Tipo_de_Garantia__c = 'Vehículo',
			FSC_Valor_Tasado__c = 700000,
			FSC_Fecha_Tasacion__c = Date.today().addDays(-5)
		);
		insert new LoanApplicationLiability(
			LoanApplicationId = pymeRechazada.Id,
			Name = 'Préstamo Pyme',
			AccountType = 'Préstamo',
			UnpaidBalanceAmount = 100000,
			MonthlyPaymentAmount = 8000
		);
		insert new FSC_Facilidad_Otra_Institucion__c(
			FSC_LoanApplicant__c = deudorPyme.Id,
			FSC_Balance__c = 50000
		);

		ResidentialLoanApplication pymeCondicional = FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_PYME,
			ESTADO_BORRADOR,
			SUBESTADO_COMPLETANDO,
			600000,
			false
		);
		pymeCondicional.FSC_CreditoAprobado__c = true;
		pymeCondicional.FSC_Aprobado_con_Condiciones__c = true;
		pymeCondicional.FSC_FechaYHoraAprobacionComite__c = Datetime.newInstance(2026, 12, 8, 16, 0, 0);
		pymeCondicional.FSC_InstanciaAprobacion__c = 'Comité de Crédito I';
		insert pymeCondicional;

		ResidentialLoanApplication pymeAprobada = FSC_FabricaDatosDocumentosAnalisisTest.crearSolicitud(
			cuenta.Id,
			TIPO_PYME,
			ESTADO_BORRADOR,
			SUBESTADO_COMPLETANDO,
			300000,
			false
		);
		pymeAprobada.FSC_CreditoAprobado__c = true;
		pymeAprobada.FSC_Aprobado_con_Condiciones__c = false;
		pymeAprobada.FSC_FechaYHoraAprobacionComite__c = null;
		pymeAprobada.FSC_FechaAprobacionCredito__c = Datetime.newInstance(2026, 12, 7, 10, 0, 0);
		pymeAprobada.FSC_InstanciaAprobacion__c = 'Analista';
		insert pymeAprobada;

		Test.startTest();
		Map<String, Object> datosRechazada = FSC_ControladorInformeCreditoPyme.construirDatos(pymeRechazada.Id);
		Map<String, Object> datosCondicional = FSC_ControladorInformeCreditoPyme.construirDatos(pymeCondicional.Id);
		Map<String, Object> datosAprobada = FSC_ControladorInformeCreditoPyme.construirDatos(pymeAprobada.Id);

		PageReference pymePage = Page.FSC_InformeCreditoPymePDF;
		pymePage.getParameters().put('id', pymeRechazada.Id);
		Test.setCurrentPage(pymePage);
		FSC_ControladorInformeCreditoPyme ctrlVf = new FSC_ControladorInformeCreditoPyme();

		PageReference invalidPage = Page.FSC_InformeCreditoPymePDF;
		invalidPage.getParameters().put('id', 'invalido');
		Test.setCurrentPage(invalidPage);
		FSC_ControladorInformeCreditoPyme ctrlInvalid = new FSC_ControladorInformeCreditoPyme();
		Test.stopTest();

		Assert.areEqual('Rechazado', datosRechazada.get('decision'), 'PYME rechazada debe informar decisión Rechazado.');
		Assert.areEqual('08/12/2026', datosRechazada.get('fechaDecision'), 'PYME rechazada debe informar fecha de rechazo.');
		Assert.areEqual('Analista + Subgerente o Gerente', datosRechazada.get('instanciaDecision'), 'PYME debe informar instancia.');
		Assert.areEqual('Rechazado', ctrlVf.datos.get('decision'), 'Constructor VF PYME debe informar Rechazado.');
		Assert.isNotNull(ctrlInvalid.datos, 'Id inválido debe inicializar mapa vacío sin excepción.');

		Assert.areEqual('Aprobado con condiciones', datosCondicional.get('decision'), 'PYME aprobada con condiciones debe reflejarlo.');
		Assert.areEqual('08/12/2026', datosCondicional.get('fechaDecision'), 'PYME aprobada debe informar fecha de aprobación.');
		Assert.areEqual('Comité de Crédito I', datosCondicional.get('instanciaDecision'), 'PYME debe informar comité.');

		Assert.areEqual('Aprobado', datosAprobada.get('decision'), 'PYME aprobada simple debe informar Aprobado.');
		Assert.areEqual('07/12/2026', datosAprobada.get('fechaDecision'), 'PYME debe usar FSC_FechaAprobacionCredito__c como fallback.');
	}

	@IsTest
	static void shouldReturnEmptySafely_WhenConsultaReceivesNullOrEmptyInputs() {
		Test.startTest();
		Assert.isNull(FSC_ConsultaDocumentosAnalisisCredito.seleccionarSolicitud(null));
		Assert.isNull(FSC_ConsultaDocumentosAnalisisCredito.seleccionarCuenta(null));
		Assert.isTrue(FSC_ConsultaDocumentosAnalisisCredito.seleccionarParticipantes(null).isEmpty());
		Assert.isNull(FSC_ConsultaDocumentosAnalisisCredito.seleccionarEmpleo(null));
		Assert.isTrue(FSC_ConsultaDocumentosAnalisisCredito.seleccionarIngresos(null).isEmpty());
		Assert.isTrue(FSC_ConsultaDocumentosAnalisisCredito.seleccionarDeudas(null).isEmpty());
		Assert.isTrue(FSC_ConsultaDocumentosAnalisisCredito.seleccionarFacilidadesExternas(null).isEmpty());
		Assert.isTrue(FSC_ConsultaDocumentosAnalisisCredito.seleccionarFacilidadesExternas(new Set<Id>()).isEmpty());
		Assert.isTrue(FSC_ConsultaDocumentosAnalisisCredito.seleccionarActivos(null).isEmpty());
		Assert.isTrue(FSC_ConsultaDocumentosAnalisisCredito.seleccionarGarantias(null).isEmpty());
		Assert.isTrue(FSC_ConsultaDocumentosAnalisisCredito.seleccionarFacilidadesCredito(null).isEmpty());
		Assert.isTrue(FSC_ConsultaDocumentosAnalisisCredito.seleccionarEvidenciasIngresos(null).isEmpty());
		Assert.areEqual('', FSC_ConsultaDocumentosAnalisisCredito.seleccionarHistorialPago(null));
		Assert.isTrue(FSC_ConsultaDocumentosAnalisisCredito.seleccionarExcepciones(null).isEmpty());
		Assert.isNull(FSC_ConsultaDocumentosAnalisisCredito.seleccionarUltimaDecisionProceso(null));
		Assert.isNull(FSC_ConsultaDocumentosAnalisisCredito.seleccionarFechaEvaluacionAnalista(null));
		FSC_ConsultaDocumentosAnalisisCredito.seleccionarTasaCambioActual();
		Test.stopTest();
	}
}
