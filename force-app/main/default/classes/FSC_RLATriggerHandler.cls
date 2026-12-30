public with sharing class FSC_RLATriggerHandler {
	private static final String ACTO_NUMERO_PAGARE_FIELD = 'FSC_ActoNumeroPagare__c';
	private static final String NUMERO_FOLIO_PAGARE_FIELD = 'FSC_NumeroFolioPagare__c';
	private static final String SUBESTADO_PENDIENTE_PLANILLA_DESEMBOLSO = 'Pendiente planilla de desembolso';
	private static final String STATUS_CERRADA_GANADA = 'Cerrada Ganada';
	private static final String STATUS_CERRADA_PERDIDA = 'Cerrada Perdida';
	private static final Id PYME_RECORD_TYPE_ID = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
		.get('FSC_Solicitud_Credito_PYME')
		.getRecordTypeId();
	private static final Id HIPOTECARIO_RECORD_TYPE_ID = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
		.get('FSC_Solicitud_Credito_Hipotecario')
		.getRecordTypeId();
	private static final Id VEHICULO_RECORD_TYPE_ID = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
		.get('FSC_Solicitud_Credito_Vehiculo')
		.getRecordTypeId();
	private static final Id CONSUMO_RECORD_TYPE_ID = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
		.get('FSC_Solicitud_Credito_Consumo')
		.getRecordTypeId();
	private static final String MONEDA_PESOS = '1';
	private static Map<Id, String> pendingCreationNames = new Map<Id, String>();

	private static Boolean isSettingRequestNumber = false;
	@TestVisible
	private static Boolean testAllowEnqueueBuroOnInsert = false;

	public static void afterInsert(List<ResidentialLoanApplication> newRLA) {
		if (newRLA == null || newRLA.isEmpty()) {
			return;
		}
		FSC_CapturaOperacionesService.notificarAsignaciones(newRLA, null);
		FSC_VisadoDesembolsoSharingService.compartirSiCorresponde(newRLA, null);
		List<ResidentialLoanApplication> recordsToUpdate = new List<ResidentialLoanApplication>();
		Set<Id> residentialLoanApplicationIds = new Set<Id>();
		Integer nameLength = ResidentialLoanApplication.Name.getDescribe().getLength();
		for (ResidentialLoanApplication rla : newRLA) {
			if (rla == null) {
				continue;
			}
			if (
				rla.FSC_Subestado__c == 'En Motor Buró' &&
				String.isBlank(rla.FSC_Resultado_Buro__c) &&
				rla.RecordTypeId != PYME_RECORD_TYPE_ID
			) {
				// PYME consulta Buró únicamente mediante FSC_APIBuroCreditoPyme.
				residentialLoanApplicationIds.add(rla.Id);
			}
			if (String.isBlank(rla.Name) || String.isBlank(rla.FSC_NumeroSolicitud__c)) {
				continue;
			}
			String suffix = ' - ' + rla.FSC_NumeroSolicitud__c;
			if (!rla.Name.endsWith(suffix)) {
				pendingCreationNames.put(rla.Id, rla.Name.left(nameLength - suffix.length()) + suffix);
				recordsToUpdate.add(new ResidentialLoanApplication(Id = rla.Id));
			}
		}
		if (!recordsToUpdate.isEmpty()) {
			isSettingRequestNumber = true;
			try {
				// El autonumérico existe después del insert. El update llega sin cambios de Name
				// al Flow de bloqueo; el before update completa únicamente estos nombres de creación.
				update as user recordsToUpdate;
			} finally {
				isSettingRequestNumber = false;
				for (ResidentialLoanApplication rla : recordsToUpdate) {
					pendingCreationNames.remove(rla.Id);
				}
			}
		}
		if (!residentialLoanApplicationIds.isEmpty() && (!Test.isRunningTest() || testAllowEnqueueBuroOnInsert)) {
			callToResidentialLoanApplication(residentialLoanApplicationIds);
		}
	}

	public static void beforeInsert(List<ResidentialLoanApplication> newRLA) {
		assignDefaultCurrency(newRLA);
		syncFirstPaymentDatesWithInterestRevision(newRLA);
		recalculateInstallmentAmount(newRLA, null);
		recalculateApprovedInstallmentAmount(newRLA, null);
		FSC_CreditPolicyGuard.validateApplications(newRLA, null);
		FSC_CapturaOperacionesService.asignarResponsables(newRLA);
		FSC_DeudaConsolidadaBVService.asignarEnSolicitudes(newRLA);
		recalculateCommitteeAmount(newRLA, null);
		validateUniquePagareFields(newRLA, null);
	}

	// Hipotecario, Vehículo y Consumo quedan en pesos si la creación no informa moneda; se conserva cualquier moneda recibida.
	@TestVisible
	private static void assignDefaultCurrency(List<ResidentialLoanApplication> newRLA) {
		for (ResidentialLoanApplication rla : newRLA) {
			if (
				(rla.RecordTypeId == HIPOTECARIO_RECORD_TYPE_ID ||
				 rla.RecordTypeId == VEHICULO_RECORD_TYPE_ID ||
				 rla.RecordTypeId == CONSUMO_RECORD_TYPE_ID) &&
				String.isBlank(rla.FSC_Moneda__c)
			) {
				rla.FSC_Moneda__c = MONEDA_PESOS;
			}
		}
	}

	// Mantiene Fecha primer pago interés y Fecha primer pago capital sincronizadas con FSC_FechaRevisionInteres__c.
	@TestVisible
	private static void syncFirstPaymentDatesWithInterestRevision(List<ResidentialLoanApplication> solicitudes) {
		if (solicitudes == null || solicitudes.isEmpty()) {
			return;
		}
		Date todayDate = Date.today();
		for (ResidentialLoanApplication rla : solicitudes) {
			if (rla == null || rla.FSC_PeriodoTasa__c == null) {
				continue;
			}
			Date targetDate = todayDate.addMonths(Integer.valueOf(rla.FSC_PeriodoTasa__c));
			rla.FSC_FechaPrimerPagoInteres__c = targetDate;
			rla.FSC_FechaPrimerPagoCapital__c = targetDate;
		}
	}

	public static void beforeUpdate(List<ResidentialLoanApplication> newRLA, Map<Id, ResidentialLoanApplication> oldRLA) {
		recalculateInstallmentAmount(newRLA, oldRLA);
		recalculateCommitteeAmount(newRLA, oldRLA);
		FSC_InstanciasCreditoService.completarAprobacion(newRLA, oldRLA);
		FSC_CreditoAprobadoLockService.validarCamposCriticosSolicitud(newRLA, oldRLA);
		syncFirstPaymentDatesWithInterestRevision(newRLA);
		recalculateApprovedInstallmentAmount(newRLA, oldRLA);
		for (ResidentialLoanApplication rla : newRLA) {
			if (pendingCreationNames.containsKey(rla.Id)) {
				rla.Name = pendingCreationNames.remove(rla.Id);
			}
		}
		stampWonClosureDate(newRLA, oldRLA);
		stampLostClosureDate(newRLA, oldRLA);
		FSC_CreditPolicyGuard.validateApplications(newRLA, oldRLA);
		FSC_FormalizacionGarantiasService.encaminar(newRLA, oldRLA);
		FSC_CapturaOperacionesService.asignarResponsables(newRLA);
		FSC_DocumentacionContratosService.encaminarEntradas(newRLA, oldRLA);
		FSC_BancaSeguroLegalParaleloService.activarCarrilBancaSeguroYAsignaciones(newRLA, oldRLA);
		FSC_BancaSeguroLegalParaleloService.validarCompuertaSeguroYEstamparDesembolso(newRLA, oldRLA);
		FSC_GarantiaFormalizacionService.validarCierre(newRLA, oldRLA);
		validateUniquePagareFields(newRLA, oldRLA);
		for (ResidentialLoanApplication rla : newRLA) {
			ResidentialLoanApplication oldRecord = oldRLA != null ? oldRLA.get(rla.Id) : null;
			if (oldRecord != null && oldRecord.FSC_Subestado__c == 'Análisis de crédito' && rla.FSC_Subestado__c != 'Análisis de crédito') {
				rla.FSC_SubetapaAnalisis__c = null;
			}
		}
	}

	private static void redireccionarSaltoDirectoFirmas(
		List<ResidentialLoanApplication> newRLA,
		Map<Id, ResidentialLoanApplication> oldRLA
	) {
		Set<Id> candidatos = new Set<Id>();
		for (ResidentialLoanApplication rla : newRLA) {
			ResidentialLoanApplication oldRecord = oldRLA != null ? oldRLA.get(rla.Id) : null;
			if (
				oldRecord != null &&
				oldRecord.FSC_Subestado__c != rla.FSC_Subestado__c &&
				rla.FSC_Subestado__c == 'Generación de pagarés y plantillas'
			) {
				candidatos.add(rla.Id);
			}
		}
		if (candidatos.isEmpty()) {
			return;
		}
		Set<Id> elegibles = FSC_DocumentoLegalService.filtrarConsumoSaltoDirectoFirmas(candidatos);
		for (ResidentialLoanApplication rla : newRLA) {
			if (!elegibles.contains(rla.Id)) {
				continue;
			}
			rla.FSC_Subestado__c = 'Gestionar firmas';
			if (rla.OwnerId != null) {
				rla.FSC_UsuarioFormalizacion__c = rla.OwnerId;
			}
		}
	}

	@TestVisible
	private static void recalculateCommitteeAmount(
		List<ResidentialLoanApplication> solicitudes,
		Map<Id, ResidentialLoanApplication> anteriores
	) {
		for (ResidentialLoanApplication solicitud : solicitudes) {
			if (solicitud.Status == 'Borrador') {
				continue;
			}
			ResidentialLoanApplication anterior = anteriores != null ? anteriores.get(solicitud.Id) : null;
			Boolean esNuevoOEnviado = anterior == null || anterior.Status == 'Borrador';
			Boolean cambiaronMontos = anterior != null && (
				anterior.FSC_EsConsolidacionDeudas__c != solicitud.FSC_EsConsolidacionDeudas__c ||
				anterior.FSC_EsRefinanciamiento__c != solicitud.FSC_EsRefinanciamiento__c ||
				anterior.FSC_DeudaConsolidadaBV__c != solicitud.FSC_DeudaConsolidadaBV__c ||
				anterior.FSC_MontoARefinanciar__c != solicitud.FSC_MontoARefinanciar__c ||
				anterior.FSC_Monto__c != solicitud.FSC_Monto__c
			);
			// SOL-0193: homologar el catálogo no debe completar un monto histórico vacío
			// y provocar un cambio financiero durante una aprobación en curso.
			Boolean cambioCatalogo = anterior != null &&
				anterior.FSC_lineaFinanciera__c != solicitud.FSC_lineaFinanciera__c &&
				anterior.FSC_MontoComite__c == solicitud.FSC_MontoComite__c &&
				anterior.Status == solicitud.Status &&
				anterior.FSC_Subestado__c == solicitud.FSC_Subestado__c &&
				anterior.RecordTypeId == solicitud.RecordTypeId &&
				anterior.FSC_Moneda__c == solicitud.FSC_Moneda__c;
			Boolean completarMontoVacio = solicitud.FSC_MontoComite__c == null && !cambioCatalogo;
			if (esNuevoOEnviado || cambiaronMontos || completarMontoVacio) {
				solicitud.FSC_MontoComite__c = FSC_MontosConsumoService.calcularMontoComite(
					solicitud.FSC_EsConsolidacionDeudas__c,
					solicitud.FSC_EsRefinanciamiento__c,
					solicitud.FSC_DeudaConsolidadaBV__c,
					solicitud.FSC_MontoARefinanciar__c,
					solicitud.FSC_Monto__c
				);
			}
		}
	}

	@TestVisible
	private static void stampWonClosureDate(List<ResidentialLoanApplication> newRLA, Map<Id, ResidentialLoanApplication> oldRLA) {
		if (newRLA == null || newRLA.isEmpty() || oldRLA == null || oldRLA.isEmpty()) {
			return;
		}

		Datetime closureDate = System.now();
		for (ResidentialLoanApplication rla : newRLA) {
			ResidentialLoanApplication oldRecord = rla == null ? null : oldRLA.get(rla.Id);
			if (
				oldRecord != null &&
				oldRecord.Status != STATUS_CERRADA_GANADA &&
				rla.Status == STATUS_CERRADA_GANADA &&
				rla.FSC_FechaCierreGanada__c == null
			) {
				rla.FSC_FechaCierreGanada__c = closureDate;
			}
		}
	}

	// SOL-0386: la vigencia de 45 días para retomar se mide desde el cierre perdido, no desde LastModifiedDate.
	@TestVisible
	private static void stampLostClosureDate(List<ResidentialLoanApplication> newRLA, Map<Id, ResidentialLoanApplication> oldRLA) {
		if (newRLA == null || newRLA.isEmpty() || oldRLA == null || oldRLA.isEmpty()) {
			return;
		}

		Datetime closureDate = System.now();
		for (ResidentialLoanApplication rla : newRLA) {
			ResidentialLoanApplication oldRecord = rla == null ? null : oldRLA.get(rla.Id);
			if (oldRecord == null) {
				continue;
			}
			if (oldRecord.Status != STATUS_CERRADA_PERDIDA && rla.Status == STATUS_CERRADA_PERDIDA) {
				rla.FSC_FechaCierrePerdida__c = closureDate;
			} else if (oldRecord.Status == STATUS_CERRADA_PERDIDA && rla.Status != STATUS_CERRADA_PERDIDA) {
				rla.FSC_FechaCierrePerdida__c = null;
			}
		}
	}

	public static void afterUpdate(List<ResidentialLoanApplication> newRLA, Map<Id, ResidentialLoanApplication> oldRLA) {
		FSC_LoanDraftPersistenceService.reconcileSubmittedDraftChildren(newRLA, oldRLA);
		FSC_CapturaOperacionesService.compartirSolicitudes(newRLA, oldRLA);
		FSC_CapturaOperacionesService.notificarAsignaciones(newRLA, oldRLA);
		FSC_VisadoDesembolsoSharingService.compartirSiCorresponde(newRLA, oldRLA);
		FSC_FormalizacionGarantiasService.compartir(newRLA, oldRLA);
		FSC_FormalizacionNotificaciones.programar(newRLA, oldRLA);
		FSC_ServicioDocumentosAnalisisCredito.programarSegunCambioAnalisis(newRLA, oldRLA);
		FSC_BancaSeguroLegalParaleloService.compartirYProgramarPostUpdate(newRLA, oldRLA);

		Set<Id> contractGenerationIds = new Set<Id>();
		Set<Id> residentialLoanApplicationIds = new Set<Id>();
		Set<Id> solicitudCreditoRegenerationIds = new Set<Id>();
		Set<Id> planillaDesembolsoCompletedIds = new Set<Id>();
		Set<Id> gestionarFirmasIds = new Set<Id>();
		Set<Id> pagareComplementarioRegenerationIds = new Set<Id>();

		for (ResidentialLoanApplication rla : newRLA) {
			ResidentialLoanApplication oldRecord = oldRLA.get(rla.Id);
			if (oldRecord == null) {
				continue;
			}

			if (oldRecord.FSC_Subestado__c != rla.FSC_Subestado__c) {
				if (rla.FSC_Subestado__c == 'Generación de contrato') {
					// SOL-0536: En pagarés no notariales el Oficial de Negocio genera, edita y valida explícitamente el pagaré en Etapa 5.
					if (rla.FSC_Pagares_y_Plantillas_Generados__c != true && rla.RecordTypeId == PYME_RECORD_TYPE_ID && rla.FSC_RequiereContratoPagareNotarial__c == true) {
						contractGenerationIds.add(rla.Id);
					}
				} else if (rla.FSC_Subestado__c == 'En Motor Buró' && rla.RecordTypeId != PYME_RECORD_TYPE_ID) {
					// PYME consulta Buró únicamente mediante FSC_APIBuroCreditoPyme.
					residentialLoanApplicationIds.add(rla.Id);
				} else if (rla.FSC_Subestado__c == 'Gestionar firmas') {
					gestionarFirmasIds.add(rla.Id);
				}
			}

			if (!isSettingRequestNumber && FSC_RegenerarSolicitudCreditoService.shouldRegenerateSolicitudCredito(rla, oldRecord)) {
				solicitudCreditoRegenerationIds.add(rla.Id);
			}

			// Se regenera al informar o corregir el número de préstamo.
			if (oldRecord.FSC_NumeroPrestamoAbanks__c != rla.FSC_NumeroPrestamoAbanks__c && !String.isBlank(rla.FSC_NumeroPrestamoAbanks__c)) {
				pagareComplementarioRegenerationIds.add(rla.Id);
			}

			if (
				oldRecord.FSC_Desembolso_Realizado__c != true &&
				rla.FSC_Desembolso_Realizado__c == true &&
				oldRecord.FSC_Subestado__c == SUBESTADO_PENDIENTE_PLANILLA_DESEMBOLSO
			) {
				planillaDesembolsoCompletedIds.add(rla.Id);
			}
		}

		if (!contractGenerationIds.isEmpty()) {
			generacionContrato(contractGenerationIds);
		}

		if (!residentialLoanApplicationIds.isEmpty()) {
			callToResidentialLoanApplication(residentialLoanApplicationIds);
		}

		if (!solicitudCreditoRegenerationIds.isEmpty()) {
			FSC_RegenerarSolicitudCreditoService.enqueueRegeneration(solicitudCreditoRegenerationIds);
		}

		if (!planillaDesembolsoCompletedIds.isEmpty()) {
			System.enqueueJob(new FSC_AutoApproveGestionPlanillasQueueable(planillaDesembolsoCompletedIds));
		}

		if (!gestionarFirmasIds.isEmpty()) {
			FSC_ConfiguracionFirmaDocumentosService.marcarFirmasFisicasCompletasSiNoAplican(gestionarFirmasIds);
		}

		if (!pagareComplementarioRegenerationIds.isEmpty()) {
			FSC_RegenerarPagareComplementarioQbl.enqueueIfExists(pagareComplementarioRegenerationIds);
		}
	}

	public static void generacionContrato(Set<Id> residentialLoanApplicationIds) {
		FSC_GenerarContratoPDF.enqueueGeneration(residentialLoanApplicationIds);
	}

	public static void desembolsoDeCredito(ResidentialLoanApplication rla) {
		FSC_DesembolsoDeCredito.desembolso(rla);
	}

	public static void callToResidentialLoanApplication(Set<Id> residentialLoanApplicationIds) {
		System.enqueueJob(new FSC_LoanDecisionAPIQueueable(new List<Id>(residentialLoanApplicationIds)));
	}

	private static void validateUniquePagareFields(List<ResidentialLoanApplication> newRLA, Map<Id, ResidentialLoanApplication> oldRLA) {
		if (newRLA == null || newRLA.isEmpty()) {
			return;
		}

		Set<Id> currentRecordIds = new Set<Id>();
		Set<String> actoNumeroValues = new Set<String>();
		Set<String> numeroFolioValues = new Set<String>();

		Map<String, List<ResidentialLoanApplication>> recordsByActoNumero = new Map<String, List<ResidentialLoanApplication>>();
		Map<String, List<ResidentialLoanApplication>> recordsByNumeroFolio = new Map<String, List<ResidentialLoanApplication>>();
		Map<String, List<ResidentialLoanApplication>> allRecordsByActoNumero = new Map<String, List<ResidentialLoanApplication>>();
		Map<String, List<ResidentialLoanApplication>> allRecordsByNumeroFolio = new Map<String, List<ResidentialLoanApplication>>();

		for (ResidentialLoanApplication rla : newRLA) {
			if (rla == null) {
				continue;
			}

			if (rla.Id != null) {
				currentRecordIds.add(rla.Id);
			}

			ResidentialLoanApplication oldRecord = oldRLA == null ? null : oldRLA.get(rla.Id);

			String actoNumero = normalizeUniqueValue(rla.get(ACTO_NUMERO_PAGARE_FIELD));
			if (!String.isBlank(actoNumero)) {
				addRecordByValue(allRecordsByActoNumero, actoNumero, rla);
			}
			String oldActoNumero = oldRecord == null ? null : normalizeUniqueValue(oldRecord.get(ACTO_NUMERO_PAGARE_FIELD));
			if (shouldValidateUniqueValue(actoNumero, oldActoNumero)) {
				actoNumeroValues.add(actoNumero);
				addRecordByValue(recordsByActoNumero, actoNumero, rla);
			}

			String numeroFolio = normalizeUniqueValue(rla.get(NUMERO_FOLIO_PAGARE_FIELD));
			if (!String.isBlank(numeroFolio)) {
				addRecordByValue(allRecordsByNumeroFolio, numeroFolio, rla);
			}
			String oldNumeroFolio = oldRecord == null ? null : normalizeUniqueValue(oldRecord.get(NUMERO_FOLIO_PAGARE_FIELD));
			if (shouldValidateUniqueValue(numeroFolio, oldNumeroFolio)) {
				numeroFolioValues.add(numeroFolio);
				addRecordByValue(recordsByNumeroFolio, numeroFolio, rla);
			}
		}

		if (recordsByActoNumero.isEmpty() && recordsByNumeroFolio.isEmpty()) {
			return;
		}

		Map<String, Id> existingByActoNumero = getExistingRecordsByActoNumero(actoNumeroValues, currentRecordIds);
		Map<String, Id> existingByNumeroFolio = getExistingRecordsByNumeroFolio(numeroFolioValues, currentRecordIds);

		addDuplicateErrors(recordsByActoNumero, allRecordsByActoNumero, existingByActoNumero, 'El Acto número pagaré ya existe en otra solicitud.');
		addDuplicateErrors(recordsByNumeroFolio, allRecordsByNumeroFolio, existingByNumeroFolio, 'El Número de folio ya existe en otra solicitud.');
	}

	private static void addRecordByValue(Map<String, List<ResidentialLoanApplication>> recordsByValue, String value, ResidentialLoanApplication rla) {
		if (String.isBlank(value) || rla == null) {
			return;
		}

		if (!recordsByValue.containsKey(value)) {
			recordsByValue.put(value, new List<ResidentialLoanApplication>());
		}

		recordsByValue.get(value).add(rla);
	}

	private static Boolean shouldValidateUniqueValue(String newValue, String oldValue) {
		return !String.isBlank(newValue) && newValue != oldValue;
	}

	private static String normalizeUniqueValue(Object value) {
		if (value == null) {
			return null;
		}

		String normalized = String.valueOf(value).trim();
		return String.isBlank(normalized) ? null : normalized;
	}

	private static void addDuplicateErrors(
		Map<String, List<ResidentialLoanApplication>> recordsByValue,
		Map<String, List<ResidentialLoanApplication>> allRecordsByValue,
		Map<String, Id> existingByValue,
		String errorMessage
	) {
		for (String value : recordsByValue.keySet()) {
			List<ResidentialLoanApplication> records = recordsByValue.get(value);
			List<ResidentialLoanApplication> allRecords = allRecordsByValue.get(value);
			Boolean existsInCurrentTransaction = allRecords != null && allRecords.size() > 1;
			Boolean existsInDatabase = existingByValue.containsKey(value);

			if (!existsInCurrentTransaction && !existsInDatabase) {
				continue;
			}

			for (ResidentialLoanApplication rla : records) {
				rla.addError(errorMessage);
			}
		}
	}

	private static Map<String, Id> getExistingRecordsByActoNumero(Set<String> values, Set<Id> currentRecordIds) {
		Map<String, Id> existingByValue = new Map<String, Id>();
		if (values == null || values.isEmpty()) {
			return existingByValue;
		}

		for (ResidentialLoanApplication existingRecord : [
			SELECT Id, FSC_ActoNumeroPagare__c
			FROM ResidentialLoanApplication
			WHERE FSC_ActoNumeroPagare__c IN :values AND Id NOT IN :currentRecordIds
			WITH USER_MODE
		]) {
			String value = normalizeUniqueValue(existingRecord.get(ACTO_NUMERO_PAGARE_FIELD));
			if (!String.isBlank(value) && !existingByValue.containsKey(value)) {
				existingByValue.put(value, existingRecord.Id);
			}
		}

		return existingByValue;
	}

	private static Map<String, Id> getExistingRecordsByNumeroFolio(Set<String> values, Set<Id> currentRecordIds) {
		Map<String, Id> existingByValue = new Map<String, Id>();
		if (values == null || values.isEmpty()) {
			return existingByValue;
		}

		Schema.DescribeFieldResult folioFieldDescribe = ResidentialLoanApplication.SObjectType.getDescribe(SObjectDescribeOptions.DEFERRED)
			.fields.getMap()
			.get(NUMERO_FOLIO_PAGARE_FIELD)
			.getDescribe();

		Schema.DisplayType folioFieldType = folioFieldDescribe.getType();

		if (
			folioFieldType == Schema.DisplayType.Currency ||
			folioFieldType == Schema.DisplayType.Double ||
			folioFieldType == Schema.DisplayType.Integer ||
			folioFieldType == Schema.DisplayType.Percent
		) {
			Set<Decimal> decimalValues = new Set<Decimal>();
			for (String value : values) {
				try {
					decimalValues.add(Decimal.valueOf(value));
				} catch (TypeException invalidNumber) {
					continue;
				}
			}

			if (decimalValues.isEmpty()) {
				return existingByValue;
			}

			for (
				ResidentialLoanApplication existingRecord : Database.query(
					'SELECT Id, ' +
						NUMERO_FOLIO_PAGARE_FIELD +
						' FROM ResidentialLoanApplication' +
						' WHERE ' +
						NUMERO_FOLIO_PAGARE_FIELD +
						' IN :decimalValues' +
						' AND Id NOT IN :currentRecordIds'
				)
			) {
				String value = normalizeUniqueValue(existingRecord.get(NUMERO_FOLIO_PAGARE_FIELD));
				if (!String.isBlank(value) && !existingByValue.containsKey(value)) {
					existingByValue.put(value, existingRecord.Id);
				}
			}

			return existingByValue;
		}

		for (
			ResidentialLoanApplication existingRecord : Database.query(
				'SELECT Id, ' +
					NUMERO_FOLIO_PAGARE_FIELD +
					' FROM ResidentialLoanApplication' +
					' WHERE ' +
					NUMERO_FOLIO_PAGARE_FIELD +
					' IN :values' +
					' AND Id NOT IN :currentRecordIds'
			)
		) {
			String value = normalizeUniqueValue(existingRecord.get(NUMERO_FOLIO_PAGARE_FIELD));
			if (!String.isBlank(value) && !existingByValue.containsKey(value)) {
				existingByValue.put(value, existingRecord.Id);
			}
		}

		return existingByValue;
	}

	@TestVisible
	private static void recalculateInstallmentAmount(
		List<ResidentialLoanApplication> newRLA,
		Map<Id, ResidentialLoanApplication> oldRLA
	) {
		if (newRLA == null || newRLA.isEmpty()) {
			return;
		}

		for (ResidentialLoanApplication rla : newRLA) {
			if (rla == null) {
				continue;
			}

			ResidentialLoanApplication oldRecord = oldRLA == null ? null : oldRLA.get(rla.Id);
			Boolean isInsert = oldRecord == null;

			Boolean parametersChanged = isInsert ||
				oldRecord.FSC_Monto__c != rla.FSC_Monto__c ||
				oldRecord.FSC_Plazo_meses__c != rla.FSC_Plazo_meses__c ||
				oldRecord.FSC_PlazoMeses__c != rla.FSC_PlazoMeses__c ||
				oldRecord.FSC_TasaInteres__c != rla.FSC_TasaInteres__c ||
				oldRecord.FSC_FormaPago__c != rla.FSC_FormaPago__c;

			if (!parametersChanged) {
				continue;
			}

			Decimal monto = rla.FSC_Monto__c;
			Decimal tasaAnual = rla.FSC_TasaInteres__c;
			Decimal plazo = resolvePlazoMeses(rla);

			if (monto == null || monto <= 0 || plazo == null || plazo <= 0 || tasaAnual == null || tasaAnual < 0) {
				continue;
			}

			String formaPago = rla.FSC_FormaPago__c == null ? '' : rla.FSC_FormaPago__c.trim();
			Decimal cuotaCalculada = null;

			if (formaPago.containsIgnoreCase('Capital al vencimiento')) {
				cuotaCalculada = calculateInteresMensual(monto, tasaAnual);
			} else {
				cuotaCalculada = calculateCuotaFrancesa(monto, tasaAnual, plazo);
			}

			if (cuotaCalculada != null) {
				rla.FSC_Monto_De_La_Cuota__c = cuotaCalculada;
			}
		}
	}

	@TestVisible
	private static void recalculateApprovedInstallmentAmount(
		List<ResidentialLoanApplication> newRLA,
		Map<Id, ResidentialLoanApplication> oldRLA
	) {
		if (newRLA == null || newRLA.isEmpty()) {
			return;
		}

		for (ResidentialLoanApplication rla : newRLA) {
			if (rla == null) {
				continue;
			}

			ResidentialLoanApplication oldRecord = oldRLA == null ? null : oldRLA.get(rla.Id);
			Boolean isInsert = oldRecord == null;

			Boolean approvedParamsChanged = isInsert ||
				oldRecord.FSC_MontoAprobado__c != rla.FSC_MontoAprobado__c ||
				oldRecord.FSC_PlazoMesesAprobado__c != rla.FSC_PlazoMesesAprobado__c ||
				oldRecord.FSC_TasaInteresAprobada__c != rla.FSC_TasaInteresAprobada__c ||
				oldRecord.FSC_FormaPago__c != rla.FSC_FormaPago__c;

			Boolean missingOnApproval =
				rla.FSC_CuotaAprobada__c == null &&
				(rla.FSC_CreditoAprobado__c == true ||
				 rla.FSC_SolicitudAprobadaPorComite__c == true ||
				 rla.FSC_Aprobado_con_Condiciones__c == true) &&
				rla.FSC_MontoAprobado__c != null &&
				rla.FSC_PlazoMesesAprobado__c != null;

			if (!approvedParamsChanged && !missingOnApproval) {
				continue;
			}

			if (
				rla.FSC_MontoAprobado__c == null &&
				rla.FSC_PlazoMesesAprobado__c == null &&
				rla.FSC_TasaInteresAprobada__c == null
			) {
				rla.FSC_CuotaAprobada__c = null;
				continue;
			}

			Decimal montoAprobado = rla.FSC_MontoAprobado__c;
			Decimal plazoAprobado = rla.FSC_PlazoMesesAprobado__c;
			Decimal tasaAprobada = rla.FSC_TasaInteresAprobada__c != null ? rla.FSC_TasaInteresAprobada__c : rla.FSC_TasaInteres__c;

			if (montoAprobado == null || montoAprobado <= 0 || plazoAprobado == null || plazoAprobado <= 0 || tasaAprobada == null || tasaAprobada < 0) {
				continue;
			}

			String formaPago = rla.FSC_FormaPago__c == null ? '' : rla.FSC_FormaPago__c.trim();
			Decimal cuotaAprobadaCalculada = formaPago.containsIgnoreCase('Capital al vencimiento')
				? calculateInteresMensual(montoAprobado, tasaAprobada)
				: calculateCuotaFrancesa(montoAprobado, tasaAprobada, plazoAprobado);

			if (cuotaAprobadaCalculada != null) {
				rla.FSC_CuotaAprobada__c = cuotaAprobadaCalculada;
			}
		}
	}

	private static Decimal resolvePlazoMeses(ResidentialLoanApplication rla) {
		if (rla == null) {
			return null;
		}
		if (!String.isBlank(rla.FSC_Plazo_meses__c)) {
			try {
				return Decimal.valueOf(rla.FSC_Plazo_meses__c.trim());
			} catch (Exception ex) {
				// Fallback to numeric field
			}
		}
		return rla.FSC_PlazoMeses__c;
	}

	@TestVisible
	private static Decimal calculateCuotaFrancesa(Decimal monto, Decimal tasaAnual, Decimal plazoMeses) {
		if (monto == null || monto <= 0 || plazoMeses == null || plazoMeses <= 0 || tasaAnual == null) {
			return null;
		}

		if (tasaAnual == 0) {
			return (monto / plazoMeses).setScale(2, System.RoundingMode.HALF_UP);
		}

		Double r = (tasaAnual.doubleValue() / 100.0) / 12.0;
		Double baseVal = 1.0 + r;
		Double n = plazoMeses.doubleValue();
		Double factor = Math.pow(baseVal, n);
		Double cuotaDouble = (monto.doubleValue() * r * factor) / (factor - 1.0);

		return Decimal.valueOf(cuotaDouble).setScale(2, System.RoundingMode.HALF_UP);
	}

	@TestVisible
	private static Decimal calculateInteresMensual(Decimal monto, Decimal tasaAnual) {
		if (monto == null || monto <= 0 || tasaAnual == null) {
			return null;
		}
		Decimal tasaMensual = (tasaAnual / 100.0) / 12.0;
		return (monto * tasaMensual).setScale(2, System.RoundingMode.HALF_UP);
	}
}
