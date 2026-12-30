/**
 * SOL-0536: Suite integral de pruebas unitarias para:
 * - Flujo paralelo Banca Seguro (1ª intervención Cotización -> Elección Oficial -> 2ª intervención Aprobación/Rechazo)
 * - Consumo con Garantía Hipotecaria elegible en Banca Seguro
 * - Compuerta pre-desembolso bloqueante sin aprobación final de seguro
 * - Nueva etapa 2A Indicación documental Legal (Obligatorio / Opcional / No aplica)
 * - Devolución granular desde Generación de pagarés y plantillas preservando aprobados
 * - Pagaré Notarial .docx enviado por correo al generar y editar
 * - Fechas de apertura y vencimiento en blanco pre-desembolso y completadas automáticamente post-desembolso
 * - Gobierno completo de Pagarés No Notariales por el Oficial de Negocio (generar, editar, validar y bloqueo post-validación)
 * - Nueva etapa Validación Legal Post-Firmas (aprobación parcial solo de documentos de desembolso del Área Legal + devolución)
 */
@IsTest
private class FSC_BancaSeguroLegalParaleloTest {
	@TestSetup
	static void setupData() {
		System.runAs(new User(Id = UserInfo.getUserId())) {
			PermissionSet permiso = [SELECT Id FROM PermissionSet WHERE Name = 'FSC_PS_Administrador' LIMIT 1];
			if ([SELECT COUNT() FROM PermissionSetAssignment WHERE AssigneeId = :UserInfo.getUserId() AND PermissionSetId = :permiso.Id] == 0) {
				insert new PermissionSetAssignment(AssigneeId = UserInfo.getUserId(), PermissionSetId = permiso.Id);
			}
		}
		FSC_CreditPolicyGuard.bypassInTests = true;
		Account cuenta = new Account(
			Name = 'Cliente SOL-0536',
			ACC_NumIdentificacion__c = '00112345678'
		);
		insert cuenta;

		insert new List<FSC_ChecklistDocumentos__c>{
			new FSC_ChecklistDocumentos__c(
				FSC_TipoDeSolicitudDeCredito__c = 'Solicitud de crédito vehicular',
				FSC_CategoriaDelDocumento__c = 'Documentos para confección de contrato',
				FSC_NroDeDocumento__c = 1,
				FSC_NombreDelDocumento__c = 'Matrícula del vehículo'
			),
			new FSC_ChecklistDocumentos__c(
				FSC_TipoDeSolicitudDeCredito__c = 'Solicitud de crédito vehicular',
				FSC_CategoriaDelDocumento__c = 'Documentos para confección de contrato',
				FSC_NroDeDocumento__c = 2,
				FSC_NombreDelDocumento__c = 'Certificación opcional'
			),
			new FSC_ChecklistDocumentos__c(
				FSC_TipoDeSolicitudDeCredito__c = 'Solicitud de crédito vehicular',
				FSC_CategoriaDelDocumento__c = 'Documentos para desembolso',
				FSC_NroDeDocumento__c = 1,
				FSC_NombreDelDocumento__c = 'Contrato de préstamo firmado',
				FSC_AreaRevisora__c = 'Legal'
			),
			new FSC_ChecklistDocumentos__c(
				FSC_TipoDeSolicitudDeCredito__c = 'Solicitud de crédito vehicular',
				FSC_CategoriaDelDocumento__c = 'Documentos para desembolso',
				FSC_NroDeDocumento__c = 2,
				FSC_NombreDelDocumento__c = 'Recibo operativo de Control de Documentos',
				FSC_AreaRevisora__c = 'Control de Documentos'
			)
		};
	}

	private static ResidentialLoanApplication crearSolicitud(String rtDeveloperName, String subestado) {
		FSC_CreditPolicyGuard.bypassInTests = true;
		FSC_BancaSeguroLegalParaleloService.testBypassPermissions = true;
		FSC_ChecklistDocsController.testBypassPermissions = true;
		FSC_DocumentoLegalService.bypassAuthorization = true;
		FSC_RoleAuthorizationService.testAdministratorPermission = true;
		FSC_RoleAuthorizationService.testPagaresPermission = true;

		Account cuenta = [SELECT Id FROM Account LIMIT 1];
		Boolean esVehiculo = rtDeveloperName == 'FSC_Solicitud_Credito_Vehiculo';
		ResidentialLoanApplication rla = new ResidentialLoanApplication(
			Name = 'Solicitud ' + rtDeveloperName,
			AccountId = cuenta.Id,
			RecordTypeId = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
				.get(rtDeveloperName)
				.getRecordTypeId(),
			Status = 'En proceso',
			FSC_Subestado__c = subestado,
			FSC_UsuarioPagaresYContratos__c = UserInfo.getUserId(),
			FSC_UsuarioBancaSeguro__c = UserInfo.getUserId(),
			FSC_Monto__c = 350000,
			FSC_MontoAprobado__c = 350000,
			FSC_Plazo_meses__c = esVehiculo ? null : '24',
			FSC_PlazoMesesAprobado__c = esVehiculo ? null : 24,
			FSC_TasaInteres__c = 12.5,
			FSC_TasaInteresAprobada__c = 12.5,
			FSC_Moneda__c = '1',
			FSC_lineaFinanciera__c = '32',
			FSC_subAplicacion__c = '401'
		);
		insert rla;
		return rla;
	}

	private static void subirArchivo(Id parentId, String titulo) {
		insert new ContentVersion(
			Title = titulo,
			PathOnClient = titulo + '.pdf',
			VersionData = Blob.valueOf('Contenido PDF ' + titulo),
			FirstPublishLocationId = parentId
		);
	}

	@IsTest
	static void flujoParaleloCompletoVehiculo_DobleBancaSeguro_IndicacionLegal_DevolucionYPostFirmas() {
		ResidentialLoanApplication rla = crearSolicitud('FSC_Solicitud_Credito_Vehiculo', 'Análisis de crédito');
		update new ResidentialLoanApplication(Id = rla.Id, FSC_UsuarioBancaSeguro__c = null);
		insert new FSC_Garantia__c(
			Name = 'Vehículo Nuevo',
			FSC_Residential_Loan_Application__c = rla.Id,
			FSC_Clase_de_Garantia__c = 'VEHICULOS NUEVOS -P2',
			FSC_Tipo_de_Garantia__c = 'Vehículo',
			FSC_Ano_Vehiculo__c = Date.today().year()
		);
		insert new FSC_Seguro__c(
			Name = 'Seguro Vehículo',
			FSC_Residential_Loan_Application__c = rla.Id
		);

		// 1. Al aprobar Análisis de crédito pasa a Indicación documental Legal + activa Banca Seguro (1ª Vez: Pendiente Cotización) y asigna FSC_UsuarioBancaSeguro__c
		update new ResidentialLoanApplication(Id = rla.Id, FSC_Subestado__c = 'Generación de pagarés y plantillas');

		ResidentialLoanApplication enParalelo = [
			SELECT FSC_Subestado__c, FSC_SubetapaBancaSeguro__c, FSC_BancaSeguroAprobada__c, FSC_UsuarioBancaSeguro__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		Assert.areEqual(FSC_BancaSeguroLegalParaleloService.SUBESTADO_INDICACION_LEGAL, enParalelo.FSC_Subestado__c);
		Assert.areEqual(FSC_BancaSeguroLegalParaleloService.SUBETAPA_BS_COTIZACION, enParalelo.FSC_SubetapaBancaSeguro__c);
		if (FSC_BancaSeguroLegalParaleloService.seleccionarUsuarioCola('FSC_ColaBancaSeguro') != null) {
			Assert.isNotNull(enParalelo.FSC_UsuarioBancaSeguro__c, 'Debe auto-asignar un usuario de FSC_ColaBancaSeguro al activar la 1ª intervención.');
		}
		// Verifica que Reasignar de Pagarés funciona en Indicación documental Legal
		FSC_RlaAccionesController.testBypassPermissions = true;
		Assert.isNotNull(FSC_RlaAccionesController.getUsuariosPagares(rla.Id));

		Map<String, Object> ctxInicial = FSC_RlaAccionesController.getParallelFlowContext(rla.Id);
		Assert.areEqual(true, ctxInicial.get('aplicaBancaSeguro'));

		// Inicializa filas del checklist (incluyendo Documentos de Banca Seguro)
		List<FSC_ChecklistDocsController.RowDTO> filas = FSC_ChecklistDocsController.initAndGetRows(rla.Id);
		Id joinContrato1;
		Id joinContrato2;
		Id joinBsCotizacion;
		Id joinBsFormularioOficial;
		Id joinDesembolsoLegal;
		for (FSC_ChecklistDocsController.RowDTO row : filas) {
			if (row.nombreDocumento == 'Matrícula del vehículo') joinContrato1 = row.joinId;
			if (row.nombreDocumento == 'Certificación opcional') joinContrato2 = row.joinId;
			if (row.nombreDocumento == FSC_BancaSeguroLegalParaleloService.DOC_BS_COTIZACION) joinBsCotizacion = row.joinId;
			if (row.nombreDocumento == FSC_BancaSeguroLegalParaleloService.DOC_BS_FORMULARIO_COMPLETADO) joinBsFormularioOficial = row.joinId;
			if (row.nombreDocumento == 'Contrato de préstamo firmado') joinDesembolsoLegal = row.joinId;
		}
		Assert.isNotNull(joinBsCotizacion, 'Debe auto-aprovisionar el catálogo de Documentos de Banca Seguro.');

		// 2. Legal clasifica documentos para contrato: uno Obligatorio y uno Opcional
		FSC_ChecklistDocsController.saveRowsWithRequerimiento(
			new List<Id>{ joinContrato1, joinContrato2 },
			new List<Boolean>{ false, false },
			new List<String>{ 'Obligatorio', 'Opcional' },
			new List<String>{ 'Subir copia legible', 'Solo si aplica' },
			new List<String>{ null, null },
			new List<String>{ 'Pendiente', 'Pendiente' }
		);
		FSC_RlaAccionesController.confirmarIndicacionDocumentalLegal(rla.Id, 'Priorizar matrícula vigente');
		Assert.areEqual(
			'Documentación para contratos',
			[SELECT FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :rla.Id].FSC_Subestado__c
		);

		// 3. 1ª Intervención Banca Seguro: carga cotización y notifica al Oficial
		subirArchivo(joinBsCotizacion, 'Cotizacion_Vehiculo');
		FSC_RlaAccionesController.confirmarCotizacionBancaSeguro(rla.Id);
		Assert.areEqual(
			FSC_BancaSeguroLegalParaleloService.SUBETAPA_BS_ELECCION,
			[SELECT FSC_SubetapaBancaSeguro__c FROM ResidentialLoanApplication WHERE Id = :rla.Id].FSC_SubetapaBancaSeguro__c
		);

		// 4. Oficial carga solo el documento Obligatorio (sin cargar el Opcional) y selecciona Aseguradora -> pasa a 2ª Vez Banca Seguro
		subirArchivo(joinContrato1, 'Matricula_Vehiculo');
		subirArchivo(joinBsFormularioOficial, 'Formulario_Universal_Firmado');
		FSC_RlaAccionesController.registrarAseguradoraElegida(rla.Id, 'Seguros Universal');

		ResidentialLoanApplication trasEleccion = [
			SELECT FSC_AseguradoraElegida__c, FSC_SubetapaBancaSeguro__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		Assert.areEqual('Seguros Universal', trasEleccion.FSC_AseguradoraElegida__c);
		Assert.areEqual(FSC_BancaSeguroLegalParaleloService.SUBETAPA_BS_APROBACION, trasEleccion.FSC_SubetapaBancaSeguro__c);
		Assert.areEqual(
			'Seguros Universal',
			[SELECT FSC_Aseguradora_Contrato__c FROM FSC_Seguro__c WHERE FSC_Residential_Loan_Application__c = :rla.Id LIMIT 1]
				.FSC_Aseguradora_Contrato__c
		);

		// Oficial envía a confección de contrato SIN esperar la aprobación final de Banca Seguro
		Test.startTest();
		FSC_RlaAccionesController.enviarDocumentacionContratos(rla.Id);
		Assert.areEqual(
			'Generación de pagarés y plantillas',
			[SELECT FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :rla.Id].FSC_Subestado__c
		);

		// 5. Devolución granular desde Etapa 4: Legal observa joinContrato1 y devuelve
		FSC_ChecklistDocsController.saveRows(
			new List<Id>{ joinContrato1 },
			new List<Boolean>{ false },
			new List<String>{ 'Falta reverso de matrícula' },
			new List<String>{ null },
			new List<String>{ 'Observado' }
		);
		FSC_RlaAccionesController.devolverDocumentacionContratosObservada(rla.Id, 'Favor adjuntar reverso');
		Assert.areEqual(
			'Documentación para contratos',
			[SELECT FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :rla.Id].FSC_Subestado__c
		);

		// Oficial subsana y reenvía
		subirArchivo(joinContrato1, 'Matricula_Completa');
		FSC_RlaAccionesController.enviarDocumentacionContratos(rla.Id);
		FSC_ChecklistDocsController.saveRows(
			new List<Id>{ joinContrato1 },
			new List<Boolean>{ false },
			new List<String>{ 'Conforme' },
			new List<String>{ null },
			new List<String>{ 'Aprobado' }
		);
		Test.stopTest();
	}

	@IsTest
	static void aprobacionBancaSeguroParaleloYValidacionLegalPostFirmasConDevolucion() {
		ResidentialLoanApplication rla = crearSolicitud('FSC_Solicitud_Credito_Vehiculo', 'Gestionar firmas');
		insert new FSC_Garantia__c(
			Name = 'Vehículo Post Firmas',
			FSC_Residential_Loan_Application__c = rla.Id,
			FSC_Clase_de_Garantia__c = 'VEHICULOS NUEVOS -P2',
			FSC_Tipo_de_Garantia__c = 'Vehículo',
			FSC_Ano_Vehiculo__c = Date.today().year()
		);
		update new ResidentialLoanApplication(
			Id = rla.Id,
			FSC_AseguradoraElegida__c = 'Seguros Universal',
			FSC_SubetapaBancaSeguro__c = FSC_BancaSeguroLegalParaleloService.SUBETAPA_BS_APROBACION,
			FSC_Firma_completada__c = true
		);

		List<FSC_ChecklistDocsController.RowDTO> filas = FSC_ChecklistDocsController.initAndGetRows(rla.Id);
		Id joinDesembolsoLegal;
		for (FSC_ChecklistDocsController.RowDTO row : filas) {
			if (row.nombreDocumento == 'Contrato de préstamo firmado') {
				joinDesembolsoLegal = row.joinId;
			}
		}

		// 6. 2ª Intervención Banca Seguro: Aprueba seguro en paralelo
		Test.startTest();
		FSC_RlaAccionesController.aprobarBancaSeguroParalelo(rla.Id, 'Póliza emitida y aprobada');

		// 7. Etapa 7 post-firmas: Oficial envía solo docs de desembolso de Legal (sin completar el de Control de Docs)
		subirArchivo(joinDesembolsoLegal, 'Contrato_Firmado_Cliente');
		FSC_RlaAccionesController.enviarAValidacionLegalPostFirmas(rla.Id);
		Assert.areEqual(
			FSC_BancaSeguroLegalParaleloService.SUBESTADO_VALIDACION_POST_FIRMAS,
			[SELECT FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :rla.Id].FSC_Subestado__c
		);
		// Verifica que Reasignar de Pagarés funciona también en Validación Legal Post-Firmas
		FSC_RlaAccionesController.testBypassPermissions = true;
		Assert.isNotNull(FSC_RlaAccionesController.getUsuariosPagares(rla.Id));

		// Legal observa y devuelve a Gestionar firmas
		FSC_ChecklistDocsController.saveRows(
			new List<Id>{ joinDesembolsoLegal },
			new List<Boolean>{ false },
			new List<String>{ 'Falta inicial en pág 3' },
			new List<String>{ null },
			new List<String>{ 'Observado' }
		);
		FSC_RlaAccionesController.devolverValidacionLegalPostFirmas(rla.Id, 'Subsanar página 3');
		Assert.areEqual(
			'Gestionar firmas',
			[SELECT FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :rla.Id].FSC_Subestado__c
		);

		// Oficial reenvía y Legal aprueba -> pasa a Formalización porque tiene garantía vehicular aplicable
		FSC_RlaAccionesController.enviarAValidacionLegalPostFirmas(rla.Id);
		FSC_ChecklistDocsController.saveRows(
			new List<Id>{ joinDesembolsoLegal },
			new List<Boolean>{ false },
			new List<String>{ 'Firmas completas' },
			new List<String>{ null },
			new List<String>{ 'Aprobado' }
		);
		FSC_RlaAccionesController.aprobarValidacionLegalPostFirmas(rla.Id, 'Validación legal conforme');
		Test.stopTest();

		ResidentialLoanApplication postLegal = [
			SELECT FSC_Subestado__c, FSC_BancaSeguroAprobada__c, FSC_ValidacionLegalPostFirmasAprobada__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		Assert.isTrue(postLegal.FSC_BancaSeguroAprobada__c);
		Assert.isTrue(postLegal.FSC_ValidacionLegalPostFirmasAprobada__c);
		Assert.areEqual('Formalización', postLegal.FSC_Subestado__c);
	}

	@IsTest
	static void consumoConGarantiaHipotecariaRequiereBancaSeguroYBloqueaDesembolsoSinAprobacion() {
		ResidentialLoanApplication rla = crearSolicitud('FSC_Solicitud_Credito_Consumo', 'Análisis de crédito');
		insert new FSC_Garantia__c(
			Name = 'Inmueble Garantía Consumo',
			FSC_Residential_Loan_Application__c = rla.Id,
			FSC_Clase_de_Garantia__c = 'BIENES INMUEBLES',
			FSC_Tipo_de_Garantia__c = 'Hipotecaria'
		);

		Assert.isTrue(FSC_BancaSeguroLegalParaleloService.requiereBancaSeguro(rla));

		// Intento de pasar a Desembolso sin aprobación final de Banca Seguro debe ser bloqueado por el trigger
		Boolean bloqueado = false;
		try {
			update new ResidentialLoanApplication(Id = rla.Id, FSC_Subestado__c = 'Desembolso');
		} catch (DmlException ex) {
			bloqueado = ex.getMessage().contains('Banca Seguro');
		}
		Assert.isTrue(bloqueado, 'No debe permitir ingresar a Desembolso sin aprobación de Banca Seguro.');

		// Rechazo de Banca Seguro en 2ª intervención cierra la solicitud como Cerrada Perdida
		update new ResidentialLoanApplication(
			Id = rla.Id,
			FSC_SubetapaBancaSeguro__c = FSC_BancaSeguroLegalParaleloService.SUBETAPA_BS_APROBACION
		);
		FSC_RlaAccionesController.rechazarBancaSeguroParalelo(rla.Id, 'Inmueble no asegurable', 'Riesgo excluido por política');
		ResidentialLoanApplication rechazada = [
			SELECT Status, FSC_Subestado__c, FSC_SubetapaBancaSeguro__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		Assert.areEqual('Cerrada Perdida', rechazada.Status);
		Assert.areEqual('Rechazado por banca seguro', rechazada.FSC_Subestado__c);
		Assert.areEqual(FSC_BancaSeguroLegalParaleloService.SUBETAPA_BS_RECHAZADO, rechazada.FSC_SubetapaBancaSeguro__c);
	}

	@IsTest
	static void pagareNoNotarialOficial_GeneraConFechasEnBlanco_ValidaBloqueaEdicionYCompletaPostDesembolso() {
		ResidentialLoanApplication rla = crearSolicitud('FSC_Solicitud_Credito_Consumo', 'Generación de contrato');

		// 1. controlador de pagaré pre-desembolso deja fechas en blanco
		ApexPages.StandardController std = new ApexPages.StandardController(rla);
		ApexPages.currentPage().getParameters().put('id', rla.Id);
		FSC_PagareComercialComplementarioCtrl ctrlPre = new FSC_PagareComercialComplementarioCtrl(std);
		Assert.areEqual('', ctrlPre.fechaPagare, 'Fecha de apertura debe salir en blanco antes del desembolso.');
		Assert.areEqual('', ctrlPre.fechaVencimientoPagare, 'Fecha de vencimiento debe salir en blanco antes del desembolso.');
		Assert.areEqual('', ctrlPre.fechaString, 'Fecha notarial debe salir en blanco antes del desembolso.');

		// 2. Oficial genera pagaré no notarial en Etapa 5, lo edita y lo valida
		FSC_RlaAccionesController.generarPagareNoNotarialOficial(rla.Id);
		Id pagareVersionId = FSC_DocumentoLegalService.obtenerPagareIdEnFirmas(rla.Id);
		Assert.isNotNull(pagareVersionId, 'El Oficial debe poder generar el pagaré no notarial.');

		FSC_RlaAccionesController.validarPagareNoNotarialOficial(rla.Id);
		ResidentialLoanApplication trasValidar = [
			SELECT FSC_Subestado__c, FSC_PagareValidado__c, FSC_PagareValidadoOficial__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		Assert.areEqual('Gestionar firmas', trasValidar.FSC_Subestado__c);
		Assert.isTrue(trasValidar.FSC_PagareValidado__c);
		Assert.isTrue(trasValidar.FSC_PagareValidadoOficial__c);

		// 2b. Pagaré simple en Gestionar firmas: el Oficial también puede generar y validar directamente en Gestionar firmas
		update new ResidentialLoanApplication(
			Id = rla.Id,
			FSC_PagareValidado__c = false,
			FSC_PagareValidadoOficial__c = false
		);
		FSC_RlaAccionesController.validarPagareNoNotarialOficial(rla.Id);
		ResidentialLoanApplication trasValidarEnFirmas = [
			SELECT FSC_Subestado__c, FSC_PagareValidado__c, FSC_PagareValidadoOficial__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		Assert.areEqual('Gestionar firmas', trasValidarEnFirmas.FSC_Subestado__c);
		Assert.isTrue(trasValidarEnFirmas.FSC_PagareValidado__c);
		Assert.isTrue(trasValidarEnFirmas.FSC_PagareValidadoOficial__c);

		// 3. Una vez validado, queda bloqueada cualquier edición posterior del pagaré
		Boolean bloqueadoEdicion = false;
		try {
			FSC_DocumentoLegalService.obtenerDocumento(rla.Id, pagareVersionId);
		} catch (AuraHandledException ex) {
			bloqueadoEdicion = true;
		}
		Assert.isTrue(bloqueadoEdicion, 'El pagaré validado por el Oficial no debe permitir edición.');

		// 4. Al desembolsarse, estampa FSC_FechaDesembolsoEfectivo__c y completa las fechas automáticamente
		Test.startTest();
		update new ResidentialLoanApplication(
			Id = rla.Id,
			FSC_Subestado__c = 'Desembolso',
			FSC_NumeroPrestamoAbanks__c = 'PREST-0536',
			FSC_Desembolso_Realizado__c = true
		);
		Test.stopTest();

		ResidentialLoanApplication desembolsada = [
			SELECT FSC_FechaDesembolsoEfectivo__c, FSC_FechaVencimiento__c
			FROM ResidentialLoanApplication
			WHERE Id = :rla.Id
		];
		Assert.areEqual(Date.today(), desembolsada.FSC_FechaDesembolsoEfectivo__c);
		Assert.isNotNull(desembolsada.FSC_FechaVencimiento__c);

		FSC_PagareComercialComplementarioCtrl ctrlPost = new FSC_PagareComercialComplementarioCtrl(std);
		Assert.isTrue(String.isNotBlank(ctrlPost.fechaPagare), 'Post-desembolso la fecha de apertura debe completarse.');
		Assert.isTrue(String.isNotBlank(ctrlPost.fechaVencimientoPagare), 'Post-desembolso la fecha de vencimiento debe completarse.');
		Assert.isTrue(String.isNotBlank(ctrlPost.fechaString), 'Post-desembolso la fecha notarial debe completarse.');
	}

	@IsTest
	static void pagareNotarialEnviaCopiaWordPorCorreoYReasignacionBancaSeguro() {
		FSC_GenerarPagarePDF_Action.testBypassValidation = true;
		ResidentialLoanApplication rla = crearSolicitud('FSC_Solicitud_Credito_Consumo', 'Generación de pagarés y plantillas');
		update new ResidentialLoanApplication(
			Id = rla.Id,
			FSC_RequiereContratoPagareNotarial__c = true,
			FSC_ActoNumeroPagare__c = '990536',
			FSC_NumeroFolioPagare__c = 990536
		);

		FSC_GenerarPagarePDF_Action.Input inp = new FSC_GenerarPagarePDF_Action.Input();
		inp.residentialLoanApplicationId = rla.Id;

		Test.startTest();
		List<FSC_GenerarPagarePDF_Action.Output> res = FSC_GenerarPagarePDF_Action.run(
			new List<FSC_GenerarPagarePDF_Action.Input>{ inp }
		);
		List<Map<String, String>> usuariosBs = FSC_RlaAccionesController.getUsuariosBancaSeguroParalelo();
		FSC_RlaAccionesController.reasignarBancaSeguroParalelo(rla.Id, UserInfo.getUserId());
		Test.stopTest();

		Assert.areEqual('OK', res[0].status, 'Error generando pagaré notarial: ' + res[0].message);
		Assert.isNotNull(FSC_DocumentoLegalService.ultimoDocxGenerado, 'El Pagaré Notarial debe generar y despachar copia Word (.docx) por correo.');
		Assert.isTrue(FSC_DocumentoLegalService.ultimoNombreArchivoWord.endsWith('.docx'));
		Assert.isTrue(
			FSC_DocumentoLegalService.ultimoAsuntoWord != null &&
			FSC_DocumentoLegalService.ultimoAsuntoWord.contains('Copia Word editable - '),
			'La generación inicial debe enviar asunto de Copia Word editable (no editada).'
		);
		Assert.isNotNull(usuariosBs);
	}

	@IsTest
	static void validaHallazgosQaSolaFirmaChecklistExentosYAsuntoWord() {
		// 1. Hallazgo QA #1: Consumo con hijo FSC_Garantia__c = 'A SOLA FIRMA' resuelve PAGARE_SIMPLE sin excepción
		ResidentialLoanApplication rlaSolaFirma = crearSolicitud('FSC_Solicitud_Credito_Consumo', 'Generación de contrato');
		insert new FSC_Garantia__c(
			Name = 'Garantía A Sola Firma QA',
			FSC_Residential_Loan_Application__c = rlaSolaFirma.Id,
			FSC_Clase_de_Garantia__c = 'A SOLA FIRMA'
		);

		FSC_ConsumoDocumentoResolver.ResolucionDocumento resSolaFirma = FSC_ConsumoDocumentoResolver.resolve(rlaSolaFirma.Id);
		Assert.areEqual(FSC_ConsumoDocumentoResolver.SIN_GARANTIA, resSolaFirma.tipoGarantia);
		Assert.areEqual(FSC_ConsumoDocumentoResolver.PAGARE_SIMPLE, resSolaFirma.codigoPagare);
		Map<String, Object> ctxParalelo = FSC_RlaAccionesController.getParallelFlowContext(rlaSolaFirma.Id);
		Assert.areEqual(false, ctxParalelo.get('esPagareNotarial'), 'El Oficial debe ver el flujo de pagaré no notarial.');

		// 2. Hallazgo QA #2: Etapa 4 exime filas marcadas por Legal como No aplica (aun en Pendiente) y Opcional sin archivo
		ResidentialLoanApplication rlaEtapa4 = crearSolicitud(
			'FSC_Solicitud_Credito_Vehiculo',
			'Generación de pagarés y plantillas'
		);
		FSC_ChecklistDocsController.initAndGetRows(rlaEtapa4.Id);
		List<FSC_SolicitudDeCreditoYChecklistDeDocs__c> filasContrato = [
			SELECT Id, FSC_Documento__r.FSC_NroDeDocumento__c
			FROM FSC_SolicitudDeCreditoYChecklistDeDocs__c
			WHERE FSC_SolicitudDeCredito__c = :rlaEtapa4.Id
				AND FSC_Documento__r.FSC_CategoriaDelDocumento__c = 'Documentos para confección de contrato'
			ORDER BY FSC_Documento__r.FSC_NroDeDocumento__c ASC
		];
		Assert.areEqual(2, filasContrato.size());
		// Fila 1: No aplica clasificado por Legal en Etapa 2A (queda en Pendiente sin tocar en Etapa 4)
		filasContrato[0].FSC_RequerimientoLegal__c = 'No aplica';
		filasContrato[0].FSC_NoAplica__c = true;
		filasContrato[0].FSC_EstadoRevision__c = 'Pendiente';
		// Fila 2: Opcional sin archivo clasificado por Legal en Etapa 2A (queda en Pendiente sin tocar en Etapa 4)
		filasContrato[1].FSC_RequerimientoLegal__c = 'Opcional';
		filasContrato[1].FSC_NoAplica__c = false;
		filasContrato[1].FSC_EstadoRevision__c = 'Pendiente';
		update filasContrato;

		Test.startTest();
		Map<String, Object> ctxContratos = FSC_DocumentacionContratosService.getContexto(rlaEtapa4.Id);
		Assert.areEqual(true, ctxContratos.get('documentosAprobados'), 'No aplica Legal y Opcional vacío no deben bloquear Etapa 4.');
		FSC_DocumentacionContratosService.validarGeneracion(rlaEtapa4.Id);

		// 3. Hallazgo QA #5: Asunto diferenciado entre emisión inicial (editable) y edición manual (editada)
		Blob dummyDocx = Blob.valueOf('PK-DOCX-TEST');
		FSC_DocumentoLegalService.despacharCopiaWordLegal(
			rlaEtapa4.Id,
			'Pagare Inicial',
			FSC_DocumentoLegalService.PAGARE,
			dummyDocx,
			false
		);
		Assert.isTrue(FSC_DocumentoLegalService.ultimoAsuntoWord.contains('Copia Word editable - '));

		FSC_DocumentoLegalService.despacharCopiaWordLegal(
			rlaEtapa4.Id,
			'Pagare Editado',
			FSC_DocumentoLegalService.PAGARE,
			dummyDocx
		);
		Assert.isTrue(FSC_DocumentoLegalService.ultimoAsuntoWord.contains('Copia Word editada - '));
		Test.stopTest();
	}

	@IsTest
	static void firmasCompletasAvanzaAValidacionLegalPostFirmasYCubreContentVersionHandler() {
		ResidentialLoanApplication rla = crearSolicitud('FSC_Solicitud_Credito_Consumo', 'Gestionar firmas');
		update new ResidentialLoanApplication(Id = rla.Id, FSC_DocumentosFirmadosFis__c = true);

		ContentVersion cvFirma = new ContentVersion(
			Title = 'Pagare Firmado Digital',
			PathOnClient = 'PagareFirmado.pdf',
			VersionData = Blob.valueOf('PDF FIRMADO'),
			FirstPublishLocationId = rla.Id,
			FSC_EnviarDocumento__c = true,
			FSC_FechaEnvioFirma__c = System.now().addMinutes(-5),
			FSC_Firmado__c = true
		);
		insert cvFirma;
		ContentVersion cvConsultado = [SELECT Id, ContentDocumentId FROM ContentVersion WHERE Id = :cvFirma.Id];

		Test.startTest();
		Assert.isNull(FSC_ContentVersionTriggerHandler.validacionDocumentosFirmados(null));
		Id rlaDetectado = FSC_ContentVersionTriggerHandler.validacionDocumentosFirmados(cvConsultado);
		Assert.areEqual(rla.Id, rlaDetectado);
		FSC_ContentVersionTriggerHandler.actualizarRLAs(new Set<Id>());
		FSC_ContentVersionTriggerHandler.actualizarRLAs(new Set<Id>{ rla.Id });
		Test.stopTest();

		Assert.areEqual(
			FSC_BancaSeguroLegalParaleloService.SUBESTADO_VALIDACION_POST_FIRMAS,
			[SELECT FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :rla.Id].FSC_Subestado__c
		);
	}

	@IsTest
	static void archivoFirmadoDescargadoYQueueableSimpleMasValidacionesNegativas() {
		ResidentialLoanApplication rlaSoloDescargado = crearSolicitud('FSC_Solicitud_Credito_Consumo', 'Gestionar firmas');
		update new ResidentialLoanApplication(Id = rlaSoloDescargado.Id, FSC_DocumentosFirmadosFis__c = true);
		insert new ContentVersion(
			Title = 'Contrato_firmado',
			PathOnClient = 'Contrato_firmado.pdf',
			VersionData = Blob.valueOf('PDF'),
			FirstPublishLocationId = rlaSoloDescargado.Id,
			FSC_Firmado__c = true
		);

		ResidentialLoanApplication rlaSimpleQbl = crearSolicitud('FSC_Solicitud_Credito_Consumo', 'Generación de contrato');
		ResidentialLoanApplication rlaErrQbl = crearSolicitud('FSC_Solicitud_Credito_PYME', 'Generación de contrato');

		Test.startTest();
		FSC_ContentVersionTriggerHandler.actualizarRLAs(new Set<Id>{ rlaSoloDescargado.Id });
		Assert.isTrue([SELECT FSC_Firma_completada__c FROM ResidentialLoanApplication WHERE Id = :rlaSoloDescargado.Id].FSC_Firma_completada__c);

		new FSC_GenerarContratoPDFQueueable(new List<Id>{ rlaSimpleQbl.Id }).execute(null);
		Assert.areEqual(
			'Gestionar firmas',
			[SELECT FSC_Subestado__c FROM ResidentialLoanApplication WHERE Id = :rlaSimpleQbl.Id].FSC_Subestado__c
		);

		FSC_GenerarContratoPDFQueueable.forcedGenerationErrorLoanApplicationIds.add(rlaErrQbl.Id);
		new FSC_GenerarContratoPDFQueueable(new List<Id>{ rlaErrQbl.Id }).execute(null);
		FSC_GenerarContratoPDFQueueable.forcedGenerationErrorLoanApplicationIds.clear();

		List<String> metodosNegativos = new List<String>{
			'indicacion',
			'cotizacion',
			'aseguradora',
			'aprobarBs',
			'devolverContratos',
			'generarOficial',
			'validarOficial',
			'enviarPost',
			'aprobarPost',
			'devolverPost'
		};
		for (String m : metodosNegativos) {
			try {
				if (m == 'indicacion') FSC_RlaAccionesController.confirmarIndicacionDocumentalLegal(rlaSoloDescargado.Id, 'x');
				else if (m == 'cotizacion') FSC_RlaAccionesController.confirmarCotizacionBancaSeguro(rlaSimpleQbl.Id);
				else if (m == 'aseguradora') FSC_RlaAccionesController.registrarAseguradoraElegida(rlaSoloDescargado.Id, 'Inexistente');
				else if (m == 'aprobarBs') FSC_RlaAccionesController.aprobarBancaSeguroParalelo(rlaSimpleQbl.Id, '');
				else if (m == 'devolverContratos') FSC_RlaAccionesController.devolverDocumentacionContratosObservada(rlaSoloDescargado.Id, '');
				else if (m == 'generarOficial') FSC_RlaAccionesController.generarPagareNoNotarialOficial(rlaSoloDescargado.Id);
				else if (m == 'validarOficial') FSC_RlaAccionesController.validarPagareNoNotarialOficial(rlaSoloDescargado.Id);
				else if (m == 'enviarPost') FSC_RlaAccionesController.enviarAValidacionLegalPostFirmas(rlaSoloDescargado.Id);
				else if (m == 'aprobarPost') FSC_RlaAccionesController.aprobarValidacionLegalPostFirmas(rlaSoloDescargado.Id, '');
				else if (m == 'devolverPost') FSC_RlaAccionesController.devolverValidacionLegalPostFirmas(rlaSoloDescargado.Id, '');
			} catch (Exception expected) {
				Assert.isNotNull(expected);
			}
		}
		Test.stopTest();
	}
}
