public with sharing class FSC_ActaComitePDFController {
	public String actaNumero { get; private set; }
	public String actaFecha { get; private set; }
	public String horaInicio { get; private set; }
	public String horaFin { get; private set; }

	public String textoQuorum { get; private set; }
	public String textoObjetivo { get; private set; }

	public List<ActaRow> actas { get; private set; }
	public List<ActaSection> seccionesActa { get; private set; }
	public List<MiembroComite> miembrosComite { get; private set; }
	public String confirmacionRemota { get; private set; }
	public String tituloInstancia { get; private set; }
	public String descripcionInstancia { get; private set; }
	public Boolean mostrarQuorumYHorario { get; private set; }
	public Boolean mostrarGarantiaSecundaria { get; private set; }
	public Boolean mostrarObservaciones { get; private set; }
	public Boolean mostrarNotasRemotas { get; private set; }
	public String labelDecision { get; private set; }
	private String currentInstancia;

	private static final Set<String> COMMITTEE_PROCESS_NAMES = new Set<String>{
		'FSC_ComiteDeCredito',
		'FSC_InstanciasAprobacionCredito',
		'FSC_InstanciasCreditoComercial'
	};

	public class ActaDocumentData {
		@AuraEnabled
		public String actaNumero { get; set; }
		@AuraEnabled
		public String actaFecha { get; set; }
		@AuraEnabled
		public String textoQuorum { get; set; }
		@AuraEnabled
		public String textoObjetivo { get; set; }
		@AuraEnabled
		public String confirmacionRemota { get; set; }
		@AuraEnabled
		public List<ActaSection> seccionesActa { get; set; }
		@AuraEnabled
		public List<MiembroComite> miembrosComite { get; set; }
	}

	public class PdfDownload {
		@AuraEnabled
		public String fileName { get; set; }
		@AuraEnabled
		public String base64Data { get; set; }
	}

	private class ActaEdits {
		public String actaNumero { get; set; }
		public String textoQuorum { get; set; }
		public String textoObjetivo { get; set; }
		public String confirmacionRemota { get; set; }
		public List<ActaMemberEdit> miembros { get; set; }
		public List<ActaRowEdit> rows { get; set; }
	}

	private class ActaMemberEdit {
		public Integer index { get; set; }
		public Map<String, String> values { get; set; }
	}

	private class ActaRowEdit {
		public Integer sectionIndex { get; set; }
		public Integer rowIndex { get; set; }
		public Map<String, String> values { get; set; }
	}

	public class ActaSection {
		@AuraEnabled
		public String titulo { get; set; }
		@AuraEnabled
		public List<ActaRow> solicitudes { get; set; }

		public ActaSection(String titulo, List<ActaRow> solicitudes) {
			this.titulo = titulo;
			this.solicitudes = solicitudes;
		}
	}

	public class ActaRow {
		@AuraEnabled
		public Integer numero { get; set; }
		@AuraEnabled
		public String sucursal { get; set; }
		@AuraEnabled
		public String oficial { get; set; }
		@AuraEnabled
		public String nombreCliente { get; set; }
		@AuraEnabled
		public String nombreCodeudor { get; set; }
		@AuraEnabled
		public String tipoFacilidad { get; set; }

		@AuraEnabled
		public String montoSolicitado { get; set; }
		@AuraEnabled
		public String montoAprobado { get; set; }

		@AuraEnabled
		public String cuotaSolicitada { get; set; }
		@AuraEnabled
		public String plazoSolicitado { get; set; }
		@AuraEnabled
		public String tasaRefSolicitada { get; set; }
		@AuraEnabled
		public String cuotaAprobada { get; set; }
		@AuraEnabled
		public String plazoAprobado { get; set; }
		@AuraEnabled
		public String tasaRefAprobada { get; set; }

		@AuraEnabled
		public String garantiaPrincipal { get; set; }
		@AuraEnabled
		public String valorGarantiaPrincipal { get; set; }
		@AuraEnabled
		public String descGarantiaPrincipal { get; set; }

		@AuraEnabled
		public String garantiaSecundaria { get; set; }
		@AuraEnabled
		public String valorGarantiaSecundaria { get; set; }
		@AuraEnabled
		public String descGarantiaSecundaria { get; set; }

		@AuraEnabled
		public String decisionComite { get; set; }
		@AuraEnabled
		public String condicion { get; set; }
		@AuraEnabled
		public String observaciones { get; set; }
	}

	public class MiembroComite {
		@AuraEnabled
		public String nombre { get; set; }
		@AuraEnabled
		public String perfil { get; set; }
		@AuraEnabled
		public String funcion { get; set; }
		@AuraEnabled
		public String modalidad { get; set; }
	}

	/**
	 * Selector interno sin restricción de OWD Private para garantizar que el Secretario
	 * y miembros autorizados del Comité visualicen todas las solicitudes decididas en la fecha.
	 */
	private without sharing class ActaDataSelector {
		public Map<Id, String> queryCommitteeDecisions(DateTime startDate, DateTime endDate) {
			Map<Id, String> decisionByRlaId = new Map<Id, String>();
			for (ProcessInstance process : [
				SELECT TargetObjectId, Status
				FROM ProcessInstance
				WHERE
					ProcessDefinition.DeveloperName IN :COMMITTEE_PROCESS_NAMES
					AND Status IN ('Approved', 'Rejected')
					AND CompletedDate >= :startDate
					AND CompletedDate <= :endDate
				ORDER BY CompletedDate ASC, Id ASC
			]) {
				decisionByRlaId.put(process.TargetObjectId, process.Status);
			}
			return decisionByRlaId;
		}

		public Integer countEligibleApplications(DateTime startDate, DateTime endDate, Set<Id> rlaIdsDecidedByProcess) {
			return [
				SELECT COUNT()
				FROM ResidentialLoanApplication
				WHERE
					(FSC_InstanciaAprobacion__c = NULL
					OR ((FSC_InstanciaAprobacion__c LIKE 'Comité%'
					OR FSC_InstanciaAprobacion__c = 'Instancia D'
					OR FSC_InstanciaAprobacion__c = 'Subgerente + Gerente'
					OR FSC_InstanciaAprobacion__c = 'Analista'
					OR FSC_InstanciaAprobacion__c = 'Analista + Subgerente o Gerente')
					AND FSC_RevisionAnalistaCompleta__c = TRUE))
					AND ((FSC_FechaYHoraAprobacionComite__c >= :startDate
					AND FSC_FechaYHoraAprobacionComite__c <= :endDate)
					OR Id IN :rlaIdsDecidedByProcess)
			];
		}

		public List<ResidentialLoanApplication> queryEligibleApplications(
			DateTime startDate,
			DateTime endDate,
			Set<Id> rlaIdsDecidedByProcess
		) {
			return [
				SELECT
					Id,
					Account.Name,
					RecordType.DeveloperName,
					FSC_Monto__c,
					FSC_Cuotas__c,
					CreatedBy.Name,
					FSC_PlazoMeses__c,
					FSC_Plazo_meses__c,
					FSC_FormaPago__c,
					FSC_TasaInteres__c,
					FSC_TipoCredito__c,
					FSC_MontoAprobado__c,
					FSC_DecisionComite__c,
					FSC_Aprobado_con_Condiciones__c,
					FSC_SolicitudAprobadaPorComite__c,
					FSC_CondicionComite__c,
					FSC_OtrasCondicionesComite__c,
					FSC_Tipo_de_Garantia__c,
					FSC_Descripcion_de_la_Garantia__c,
					FSC_Monto_De_La_Cuota__c,
					FSC_CuotaAprobada__c,
					FSC_MontoCuotaRegular__c,
					FSC_PlazoMesesAprobado__c,
					FSC_ObservacionesComite__c,
					FSC_TasaInteresAprobada__c,
					FSC_Valor_de_la_Garantia__c,
					FSC_MontoTotalCuotaMensual__c,
					FSC_InstanciaAprobacion__c
				FROM ResidentialLoanApplication
				WHERE
					(FSC_InstanciaAprobacion__c = NULL
					OR ((FSC_InstanciaAprobacion__c LIKE 'Comité%'
					OR FSC_InstanciaAprobacion__c = 'Instancia D'
					OR FSC_InstanciaAprobacion__c = 'Subgerente + Gerente'
					OR FSC_InstanciaAprobacion__c = 'Analista'
					OR FSC_InstanciaAprobacion__c = 'Analista + Subgerente o Gerente')
					AND FSC_RevisionAnalistaCompleta__c = TRUE))
					AND ((FSC_FechaYHoraAprobacionComite__c >= :startDate
					AND FSC_FechaYHoraAprobacionComite__c <= :endDate)
					OR Id IN :rlaIdsDecidedByProcess)
				ORDER BY FSC_MontoAprobado__c DESC NULLS LAST, FSC_FechaYHoraAprobacionComite__c ASC, Id ASC
			];
		}

		public List<LoanApplicationAsset> queryAssets(Set<Id> rlaIds) {
			if (rlaIds == null || rlaIds.isEmpty()) {
				return new List<LoanApplicationAsset>();
			}
			return [
				SELECT Id, AssetType, CashOrMarketValue, LoanApplicationId, FSC_Descripcion_de_la_Garantia__c, FSC_MonedaGarantia__c
				FROM LoanApplicationAsset
				WHERE LoanApplicationId IN :rlaIds
				ORDER BY CreatedDate ASC, Id ASC
			];
		}

		public List<FSC_Garantia__c> queryGuarantees(Set<Id> rlaIds) {
			if (rlaIds == null || rlaIds.isEmpty()) {
				return new List<FSC_Garantia__c>();
			}
			return [
				SELECT Id, FSC_Residential_Loan_Application__c
				FROM FSC_Garantia__c
				WHERE FSC_Residential_Loan_Application__c IN :rlaIds
			];
		}

		public List<LoanApplicant> queryCoBorrowers(Set<Id> rlaIds) {
			if (rlaIds == null || rlaIds.isEmpty()) {
				return new List<LoanApplicant>();
			}
			return [
				SELECT
					Id,
					LoanApplicationId,
					Name,
					FSC_Nombre__c,
					FSC_PrimerApellido__c,
					FSC_SegundoApellido__c,
					FSC_TipoSolicitante__c
				FROM LoanApplicant
				WHERE LoanApplicationId IN :rlaIds AND FSC_TipoSolicitante__c != 'Deudor'
				ORDER BY CreatedDate ASC, Id ASC
			];
		}
	}

	public FSC_ActaComitePDFController() {
		Map<String, String> p = ApexPages.currentPage().getParameters();
		Date actaDate = Date.valueOf(p.get('actaDate'));
		initializeInstanceConfig(p.get('instancia'));
		initializeDocument(actaDate, p);
		applyEdits(p.get('editData'));
	}

	private FSC_ActaComitePDFController(Date actaDate) {
		this(actaDate, null);
	}

	private FSC_ActaComitePDFController(Date actaDate, String instancia) {
		initializeInstanceConfig(instancia);
		Map<String, String> params = new Map<String, String>();
		if (String.isNotBlank(instancia)) {
			params.put('instancia', instancia);
		}
		initializeDocument(actaDate, params);
	}

	public static DateTime buildDayStart(Date actaDate) {
		return DateTime.newInstance(actaDate, Time.newInstance(0, 0, 0, 0));
	}

	public static DateTime buildDayEnd(Date actaDate) {
		return DateTime.newInstance(actaDate, Time.newInstance(23, 59, 59, 999));
	}

	public static Integer countEligibleApplications(Date actaDate) {
		return countEligibleApplications(actaDate, null);
	}

	public static Integer countEligibleApplications(Date actaDate, String instancia) {
		if (actaDate == null) {
			return 0;
		}
		validateObjectReadAccess();
		ActaDataSelector selector = new ActaDataSelector();
		DateTime startDt = buildDayStart(actaDate);
		DateTime endDt = buildDayEnd(actaDate);
		Map<Id, String> decisions = selector.queryCommitteeDecisions(startDt, endDt);
		String instFilter = resolveInstanciaFilter(instancia);
		if (instFilter == null) {
			return selector.countEligibleApplications(startDt, endDt, decisions.keySet());
		}
		List<ResidentialLoanApplication> allApps = selector.queryEligibleApplications(startDt, endDt, decisions.keySet());
		Integer cnt = 0;
		for (ResidentialLoanApplication app : allApps) {
			if (app.FSC_InstanciaAprobacion__c == instFilter) {
				cnt++;
			}
		}
		return cnt;
	}

	private static void validateObjectReadAccess() {
		if (!Schema.sObjectType.ResidentialLoanApplication.isAccessible()) {
			throw new AuraHandledException('No cuenta con permisos de lectura sobre Solicitudes de Crédito.');
		}
	}

		public static String resolveInstanciaFilter(String rawInstancia) {
		if (String.isBlank(rawInstancia)) {
			return null;
		}
		String inst = rawInstancia.trim().toUpperCase();
		if (inst == 'A') return 'Analista';
		if (inst == 'B') return 'Analista + Subgerente o Gerente';
		if (inst == 'C') return 'Subgerente + Gerente';
		if (inst == 'D') return 'Instancia D';
		if (inst == 'COMITE_I') return 'Comité I';
		if (inst == 'COMITE_II') return 'Comité II';
		if (inst == 'COMITE_SUPERIOR') return 'Comité Superior';
		return null;
	}

	private void initializeInstanceConfig(String rawInstancia) {
		String inst = String.isBlank(rawInstancia) ? 'COMITE_I' : rawInstancia.trim().toUpperCase();
		currentInstancia = inst;
		Boolean isPersonal = (inst == 'A' || inst == 'B' || inst == 'C');
		Boolean isComite = (inst == 'COMITE_I' || inst == 'COMITE_II' || inst == 'COMITE_SUPERIOR');
		mostrarQuorumYHorario = isComite;
		mostrarNotasRemotas = isComite;
		mostrarGarantiaSecundaria = !isPersonal;
		mostrarObservaciones = !isPersonal;
		labelDecision = isPersonal ? 'DECISION.' : 'DECISION COMITE.';
		if (inst == 'A') {
			tituloInstancia = 'INSTANCIA DE APROBACION A';
			descripcionInstancia = 'Créditos Personales aprobados por Analista de Créditos Personales.';
		} else if (inst == 'B') {
			tituloInstancia = 'INSTANCIA DE APROBACION B';
			descripcionInstancia = 'Créditos Personales aprobados por Analista + Subgerente o Gerente.';
		} else if (inst == 'C') {
			tituloInstancia = 'INSTANCIA DE APROBACION C';
			descripcionInstancia = 'Créditos Personales aprobados por Subgerente + Gerente.';
		} else if (inst == 'D') {
			tituloInstancia = 'INSTANCIA DE APROBACION D';
			descripcionInstancia = 'Créditos Comerciales.';
		} else if (inst == 'COMITE_II') {
			tituloInstancia = 'COMITÉ DE CREDITO II';
			descripcionInstancia = 'Comité de Crédito II.';
		} else if (inst == 'COMITE_SUPERIOR') {
			tituloInstancia = 'COMITÉ SUPERIOR';
			descripcionInstancia = 'Comité Superior de Crédito.';
		} else {
			tituloInstancia = 'COMITÉ DE CREDITO I';
			descripcionInstancia = 'Créditos Comerciales desde los RD$500,000.00, hasta los RD$2,500,000.00.';
		}
	}

	private void initializeDocument(Date actaDate, Map<String, String> p) {
		validateObjectReadAccess();
		DateTime actaDateInicio = buildDayStart(actaDate);
		DateTime actaDateFin = buildDayEnd(actaDate);

		actaNumero = nvl(p.get('actaNumero'), 'BMV-AC-C1-001/2026');
		actaFecha = (actaDate != null) ? actaDate.format() : nvl(p.get('actaFecha'), '');
		horaInicio = nvl(p.get('horaInicio'), '—');
		horaFin = nvl(p.get('horaFin'), '—');

		textoQuorum = 'El Sr. Jeffrey Omar Reyes Peña, en su función de Secretario, tomó la palabra para dar la bienvenida y validar si se cuenta con la presencia del quórum reglamentario de los Miembros, ya sea en modalidad virtual o presencial, certificando el debido cumplimiento según lo establecido en el Manual de Comités del Banco, por lo que, con la anuencia y validación del Presidente, procede a dar inicio formal a la sesión del Comité de Crédito correspondiente.';
		textoObjetivo = 'Presentar ante los Miembros de los Comités de Crédito y/o Instancias de Aprobación correspondientes, según los límites en cuanto a los montos determinados, para conocer y decidir sobre las siguientes solicitudes de créditos, garantizando una correcta aplicación de las normas y políticas de riesgo de crédito de la entidad, de acuerdo con los lineamientos establecidos.';

		confirmacionRemota = '';

		ActaDataSelector selector = new ActaDataSelector();
		Map<Id, String> committeeDecisionByRlaId = selector.queryCommitteeDecisions(actaDateInicio, actaDateFin);
		Set<Id> rlaIdsDecidedByProcess = committeeDecisionByRlaId.keySet();

		List<ResidentialLoanApplication> allApps = selector.queryEligibleApplications(
			actaDateInicio,
			actaDateFin,
			rlaIdsDecidedByProcess
		);
		String instFilter = resolveInstanciaFilter(p.get('instancia'));
		List<ResidentialLoanApplication> apps = new List<ResidentialLoanApplication>();
		for (ResidentialLoanApplication app : allApps) {
			if (instFilter == null || app.FSC_InstanciaAprobacion__c == instFilter) {
				apps.add(app);
			}
		}

		Set<Id> rlaIds = new Set<Id>();
		Set<Id> commercialRlaIds = new Set<Id>();
		for (ResidentialLoanApplication app : apps) {
			rlaIds.add(app.Id);
			if (app.RecordType?.DeveloperName == 'FSC_Solicitud_Credito_Comercial') {
				commercialRlaIds.add(app.Id);
			}
		}

		Map<Id, List<LoanApplicationAsset>> rlaIdToAssets = new Map<Id, List<LoanApplicationAsset>>();
		Map<Id, LoanApplicationAsset> commercialAssetCurrencies = new Map<Id, LoanApplicationAsset>();
		Set<Id> rlaIdsWithGuarantee = new Set<Id>();
		if (!rlaIds.isEmpty()) {
			for (LoanApplicationAsset laa : selector.queryAssets(rlaIds)) {
				if (commercialRlaIds.contains(laa.LoanApplicationId)) {
					commercialAssetCurrencies.put(laa.Id, laa);
				}
				rlaIdsWithGuarantee.add(laa.LoanApplicationId);
				if (!rlaIdToAssets.containsKey(laa.LoanApplicationId)) {
					rlaIdToAssets.put(laa.LoanApplicationId, new List<LoanApplicationAsset>());
				}
				rlaIdToAssets.get(laa.LoanApplicationId).add(laa);
			}

			for (FSC_Garantia__c guarantee : selector.queryGuarantees(rlaIds)) {
				rlaIdsWithGuarantee.add(guarantee.FSC_Residential_Loan_Application__c);
			}
		}

		Map<Id, List<String>> rlaIdToCoBorrowers = new Map<Id, List<String>>();
		if (!rlaIds.isEmpty()) {
			for (LoanApplicant applicant : selector.queryCoBorrowers(rlaIds)) {
				if (!isCoBorrowerRole(applicant.FSC_TipoSolicitante__c)) {
					continue;
				}
				String coBorrowerName = buildApplicantFullName(applicant);
				if (String.isBlank(coBorrowerName)) {
					continue;
				}
				if (!rlaIdToCoBorrowers.containsKey(applicant.LoanApplicationId)) {
					rlaIdToCoBorrowers.put(applicant.LoanApplicationId, new List<String>());
				}
				rlaIdToCoBorrowers.get(applicant.LoanApplicationId).add(coBorrowerName);
			}
		}

		Map<String, List<ActaRow>> rowsBySection = new Map<String, List<ActaRow>>{
			'COMERCIAL' => new List<ActaRow>(),
			'CONSUMO' => new List<ActaRow>(),
			'VEHICULAR' => new List<ActaRow>(),
			'HIPOTECARIO' => new List<ActaRow>()
		};

		for (ResidentialLoanApplication a : apps) {
			ActaRow r = new ActaRow();
			Boolean isPyme = isPymeCredit(a.FSC_TipoCredito__c, a.RecordType?.DeveloperName);
			r.sucursal = 'Oficina Principal';
			r.oficial = (a.CreatedBy != null) ? a.CreatedBy.Name : '';
			r.nombreCliente = (a.Account != null) ? a.Account.Name : '';
			List<String> coBorrowers = rlaIdToCoBorrowers.get(a.Id);
			r.nombreCodeudor = (coBorrowers != null && !coBorrowers.isEmpty()) ? String.join(coBorrowers, ' / ') : '';
			r.tipoFacilidad = resolveFacilityType(a.FSC_TipoCredito__c, a.RecordType?.DeveloperName, rlaIdsWithGuarantee.contains(a.Id));

			r.montoSolicitado = fmtMoney(a.FSC_Monto__c);
			r.montoAprobado = fmtMoney(a.FSC_MontoAprobado__c);

			Decimal requestedTerm = resolveRequestedTerm(a);
			r.cuotaAprobada = resolveApprovedInstallment(a, requestedTerm);
			// Conserva la cuota solicitada original (incluso en PyME) para contrastar cuota anterior vs. cuota aprobada.
			r.cuotaSolicitada = a.FSC_Monto_De_La_Cuota__c != null
				? fmtMoney(a.FSC_Monto_De_La_Cuota__c)
				: (isPyme ? r.cuotaAprobada : '');
			r.plazoSolicitado = formatTerm(requestedTerm);
			r.tasaRefSolicitada = fmtRate(a.FSC_TasaInteres__c);

			r.plazoAprobado = formatTerm(a.FSC_PlazoMesesAprobado__c);
			r.tasaRefAprobada = fmtRate(a.FSC_TasaInteresAprobada__c);

			List<LoanApplicationAsset> assetsForRLA = rlaIdToAssets.get(a.Id);

			LoanApplicationAsset gar1 = (assetsForRLA != null && assetsForRLA.size() > 0) ? assetsForRLA[0] : null;
			LoanApplicationAsset gar2 = (assetsForRLA != null && assetsForRLA.size() > 1) ? assetsForRLA[1] : null;

			r.garantiaPrincipal = (isPyme || gar1 == null || gar1.AssetType == null)
				? getPicklistLabel(ResidentialLoanApplication.FSC_Tipo_de_Garantia__c, a.FSC_Tipo_de_Garantia__c)
				: String.valueOf(gar1.AssetType);
			r.valorGarantiaPrincipal = (gar1 != null && gar1.CashOrMarketValue != null)
				? fmtAssetMoney(gar1, commercialAssetCurrencies)
				: ((a.FSC_Valor_de_la_Garantia__c != null)
					? fmtMoney(a.FSC_Valor_de_la_Garantia__c)
					: (!String.isBlank(r.garantiaPrincipal) ? fmtMoney(0) : ''));
			r.descGarantiaPrincipal = (gar1 != null && !String.isBlank(gar1.FSC_Descripcion_de_la_Garantia__c))
				? getPicklistLabel(LoanApplicationAsset.FSC_Descripcion_de_la_Garantia__c, gar1.FSC_Descripcion_de_la_Garantia__c)
				: (!String.isBlank(a.FSC_Descripcion_de_la_Garantia__c)
					? a.FSC_Descripcion_de_la_Garantia__c
					: r.garantiaPrincipal);

			r.garantiaSecundaria = (gar2 != null && gar2.AssetType != null) ? String.valueOf(gar2.AssetType) : '';
			r.valorGarantiaSecundaria = fmtAssetMoney(gar2, commercialAssetCurrencies);
			r.descGarantiaSecundaria = (gar2 != null)
				? getPicklistLabel(LoanApplicationAsset.FSC_Descripcion_de_la_Garantia__c, gar2.FSC_Descripcion_de_la_Garantia__c)
				: '';

			r.decisionComite = resolveCommitteeDecision(a, committeeDecisionByRlaId.get(a.Id));
			r.condicion = !String.isBlank(a.FSC_OtrasCondicionesComite__c)
				? a.FSC_OtrasCondicionesComite__c
				: ((a.FSC_CondicionComite__c != null) ? String.valueOf(a.FSC_CondicionComite__c) : '');
			r.observaciones = (a.FSC_ObservacionesComite__c != null) ? String.valueOf(a.FSC_ObservacionesComite__c) : '';

			String sectionKey = resolveSectionKey(a.FSC_TipoCredito__c, a.RecordType?.DeveloperName);
			rowsBySection.get(sectionKey).add(r);
		}

		actas = new List<ActaRow>();
		seccionesActa = new List<ActaSection>();
		Map<String, String> sectionTitles = new Map<String, String>{
			'COMERCIAL' => 'PRESTAMOS COMERCIALES',
			'CONSUMO' => 'PRESTAMOS DE CONSUMO',
			'VEHICULAR' => 'PRESTAMOS VEHICULARES',
			'HIPOTECARIO' => 'PRESTAMOS HIPOTECARIOS'
		};
		List<String> sectionOrder = new List<String>{ 'COMERCIAL', 'CONSUMO', 'VEHICULAR', 'HIPOTECARIO' };
		Integer rowNumber = 1;
		for (String sectionKey : sectionOrder) {
			List<ActaRow> sectionRows = rowsBySection.get(sectionKey);
			if (sectionRows.isEmpty()) {
				continue;
			}
			for (ActaRow row : sectionRows) {
				row.numero = rowNumber++;
			}
			actas.addAll(sectionRows);
			seccionesActa.add(new ActaSection(sectionTitles.get(sectionKey), sectionRows));
		}

		miembrosComite = new List<MiembroComite>();
		Map<String, FSC_MiembrosComiteParaActas__mdt> memberConfigByName = FSC_MiembrosComiteParaActas__mdt.getAll();
		List<String> memberConfigNames = new List<String>(memberConfigByName.keySet());
		memberConfigNames.sort();
		List<MiembroComite> presidentes = new List<MiembroComite>();
		List<MiembroComite> miembros = new List<MiembroComite>();
		List<MiembroComite> secretarios = new List<MiembroComite>();
		for (String memberConfigName : memberConfigNames) {
			FSC_MiembrosComiteParaActas__mdt variableMCPA = memberConfigByName.get(memberConfigName);
			if (String.isNotBlank(currentInstancia) && variableMCPA.FSC_Instancia__c != currentInstancia) {
				continue;
			}
			MiembroComite mc = new MiembroComite();
			mc.nombre = variableMCPA.FSC_Nombre__c;
			mc.perfil = variableMCPA.FSC_Perfil__c;
			mc.funcion = variableMCPA.FSC_Funcion__c;
			mc.modalidad = variableMCPA.FSC_Modalidad__c;
			String funcionLower = String.isBlank(mc.funcion) ? '' : mc.funcion.toLowerCase();
			if (funcionLower.contains('presidente')) {
				presidentes.add(mc);
			} else if (funcionLower.contains('secretario')) {
				secretarios.add(mc);
			} else {
				miembros.add(mc);
			}
		}
		miembrosComite.addAll(presidentes);
		miembrosComite.addAll(miembros);
		miembrosComite.addAll(secretarios);
	}

	@AuraEnabled(cacheable=true)
	public static ActaDocumentData getActaDocumentData(Date actaDate, String instancia) {
		if (actaDate == null) {
			throw new AuraHandledException('La fecha del acta es requerida.');
		}

		FSC_ActaComitePDFController controller = new FSC_ActaComitePDFController(actaDate, instancia);
		ActaDocumentData data = new ActaDocumentData();
		data.actaNumero = controller.actaNumero;
		data.actaFecha = controller.actaFecha;
		data.textoQuorum = controller.textoQuorum;
		data.textoObjetivo = controller.textoObjetivo;
		data.confirmacionRemota = controller.confirmacionRemota;
		data.seccionesActa = controller.seccionesActa;
		data.miembrosComite = controller.miembrosComite;
		return data;
	}

	public static ActaDocumentData getActaDocumentData(Date actaDate) {
		return getActaDocumentData(actaDate, null);
	}

	@AuraEnabled
	public static PdfDownload generateEditedPdf(Date actaDate, String instancia, String changesJson) {
		if (actaDate == null) {
			throw new AuraHandledException('La fecha del acta es requerida.');
		}
		if (String.isBlank(changesJson) || changesJson.length() > 100000) {
			throw new AuraHandledException('Los cambios del documento no son validos.');
		}

		try {
			// La deserializacion valida la estructura antes de enviarla a la pagina PDF.
			ActaEdits edits = (ActaEdits) JSON.deserialize(changesJson, ActaEdits.class);
			String validatedChanges = JSON.serialize(edits);

			PageReference pageReference = Page.FSC_ActaComitePDF;
			pageReference.getParameters().put('actaDate', String.valueOf(actaDate));
			if (String.isNotBlank(instancia)) {
				pageReference.getParameters().put('instancia', instancia);
			}
			pageReference.getParameters().put('editData', validatedChanges);

			PdfDownload download = new PdfDownload();
			download.fileName = buildFileName(actaDate);
			download.base64Data = EncodingUtil.base64Encode(pageReference.getContentAsPDF());
			return download;
		} catch (Exception e) {
			throw new AuraHandledException('No fue posible generar el documento editado: ' + e.getMessage());
		}
	}

	public static PdfDownload generateEditedPdf(Date actaDate, String changesJson) {
		return generateEditedPdf(actaDate, null, changesJson);
	}

	private void applyEdits(String changesJson) {
		if (String.isBlank(changesJson)) {
			return;
		}

		ActaEdits edits = (ActaEdits) JSON.deserialize(changesJson, ActaEdits.class);
		if (edits == null) {
			return;
		}
		if (edits.actaNumero != null) {
			actaNumero = edits.actaNumero;
		}
		if (edits.textoQuorum != null) {
			textoQuorum = edits.textoQuorum;
		}
		if (edits.textoObjetivo != null) {
			textoObjetivo = edits.textoObjetivo;
		}
		if (edits.confirmacionRemota != null) {
			confirmacionRemota = edits.confirmacionRemota;
		}
		if (edits.miembros != null && miembrosComite != null) {
			for (ActaMemberEdit memberEdit : edits.miembros) {
				if (
					memberEdit == null ||
					memberEdit.index == null ||
					memberEdit.values == null ||
					memberEdit.index < 0
				) {
					continue;
				}
				if (memberEdit.index < miembrosComite.size()) {
					applyMemberValues(miembrosComite[memberEdit.index], memberEdit.values);
				} else {
					MiembroComite newMember = new MiembroComite();
					applyMemberValues(newMember, memberEdit.values);
					miembrosComite.add(newMember);
				}
			}
		}
		if (edits.rows == null) {
			return;
		}

		for (ActaRowEdit edit : edits.rows) {
			if (
				edit == null ||
				edit.sectionIndex == null ||
				edit.rowIndex == null ||
				edit.values == null ||
				edit.sectionIndex < 0 ||
				edit.sectionIndex >= seccionesActa.size()
			) {
				continue;
			}
			List<ActaRow> sectionRows = seccionesActa[edit.sectionIndex].solicitudes;
			if (edit.rowIndex < 0 || edit.rowIndex >= sectionRows.size()) {
				continue;
			}
			applyRowValues(sectionRows[edit.rowIndex], edit.values);
		}
	}

	private static void applyMemberValues(MiembroComite member, Map<String, String> values) {
		for (String fieldName : values.keySet()) {
			String value = values.get(fieldName);
			switch on fieldName {
				when 'nombre' {
					member.nombre = value;
				}
				when 'perfil' {
					member.perfil = value;
				}
				when 'funcion' {
					member.funcion = value;
				}
				when 'modalidad' {
					member.modalidad = value;
				}
			}
		}
	}

	private static void applyRowValues(ActaRow row, Map<String, String> values) {
		for (String fieldName : values.keySet()) {
			String value = values.get(fieldName);
			switch on fieldName {
				when 'numero' {
					row.numero = String.isBlank(value) ? null : Integer.valueOf(value);
				}
				when 'sucursal' {
					row.sucursal = value;
				}
				when 'oficial' {
					row.oficial = value;
				}
				when 'nombreCliente' {
					row.nombreCliente = value;
				}
				when 'nombreCodeudor' {
					row.nombreCodeudor = value;
				}
				when 'tipoFacilidad' {
					row.tipoFacilidad = value;
				}
				when 'montoSolicitado' {
					row.montoSolicitado = value;
				}
				when 'montoAprobado' {
					row.montoAprobado = value;
				}
				when 'cuotaSolicitada' {
					row.cuotaSolicitada = value;
				}
				when 'plazoSolicitado' {
					row.plazoSolicitado = value;
				}
				when 'tasaRefSolicitada' {
					row.tasaRefSolicitada = value;
				}
				when 'cuotaAprobada' {
					row.cuotaAprobada = value;
				}
				when 'plazoAprobado' {
					row.plazoAprobado = value;
				}
				when 'tasaRefAprobada' {
					row.tasaRefAprobada = value;
				}
				when 'garantiaPrincipal' {
					row.garantiaPrincipal = value;
				}
				when 'valorGarantiaPrincipal' {
					row.valorGarantiaPrincipal = value;
				}
				when 'descGarantiaPrincipal' {
					row.descGarantiaPrincipal = value;
				}
				when 'garantiaSecundaria' {
					row.garantiaSecundaria = value;
				}
				when 'valorGarantiaSecundaria' {
					row.valorGarantiaSecundaria = value;
				}
				when 'descGarantiaSecundaria' {
					row.descGarantiaSecundaria = value;
				}
				when 'decisionComite' {
					row.decisionComite = value;
				}
				when 'condicion' {
					row.condicion = value;
				}
				when 'observaciones' {
					row.observaciones = value;
				}
			}
		}
	}

	private static String buildFileName(Date actaDate) {
		String isoDate =
			actaDate.year() +
			'-' +
			String.valueOf(actaDate.month()).leftPad(2, '0') +
			'-' +
			String.valueOf(actaDate.day()).leftPad(2, '0');
		return 'Acta_Comite_Credito_Editada_' + isoDate + '.pdf';
	}

	private static String nvl(String a, String b) {
		return String.isBlank(a) ? b : a;
	}

	private static String fmtMoney(Decimal d) {
		if (d == null)
			return '';
		return '$ ' + d.setScale(2, System.RoundingMode.HALF_UP).format();
	}

	private static String fmtAssetMoney(LoanApplicationAsset asset, Map<Id, LoanApplicationAsset> currenciesById) {
		if (asset?.CashOrMarketValue == null) {
			return '';
		}
		String assetCurrency = currenciesById.get(asset.Id)?.FSC_MonedaGarantia__c;
		if (String.isBlank(assetCurrency)) {
			return fmtMoney(asset.CashOrMarketValue);
		}
		String symbol = FSC_ContratoFormatoService.simboloMoneda(assetCurrency == 'USD' ? '2' : '1');
		return symbol + ' ' + asset.CashOrMarketValue.setScale(2, System.RoundingMode.HALF_UP).format();
	}

	private static String fmtRate(Decimal d) {
		if (d == null)
			return '';
		return d.setScale(2, System.RoundingMode.HALF_UP).format() + '%';
	}

	private static Decimal resolveRequestedTerm(ResidentialLoanApplication rla) {
		if (rla == null) {
			return null;
		}
		if (!String.isBlank(rla.FSC_Plazo_meses__c)) {
			try {
				return Decimal.valueOf(rla.FSC_Plazo_meses__c.trim());
			} catch (Exception ex) {
				// Continúa hacia campo numérico de respaldo
			}
		}
		return rla.FSC_PlazoMeses__c;
	}

	private static String formatTerm(Decimal termMonths) {
		if (termMonths == null) {
			return '';
		}
		if (termMonths == termMonths.intValue()) {
			return String.valueOf(termMonths.intValue());
		}
		return termMonths.stripTrailingZeros().toPlainString();
	}

	private static String resolveApprovedInstallment(ResidentialLoanApplication a, Decimal requestedTerm) {
		if (a.FSC_CuotaAprobada__c != null && a.FSC_CuotaAprobada__c > 0) {
			return fmtMoney(a.FSC_CuotaAprobada__c);
		}
		Decimal amount = a.FSC_MontoAprobado__c;
		Decimal termMonths = a.FSC_PlazoMesesAprobado__c;
		if (amount == null || amount <= 0 || termMonths == null || termMonths <= 0) {
			return '';
		}

		Decimal effectiveRate = a.FSC_TasaInteresAprobada__c != null ? a.FSC_TasaInteresAprobada__c : a.FSC_TasaInteres__c;
		Boolean sameConditions =
			amount == a.FSC_Monto__c &&
			termMonths == requestedTerm &&
			(a.FSC_TasaInteresAprobada__c == null || a.FSC_TasaInteresAprobada__c == a.FSC_TasaInteres__c);

		if (sameConditions && a.FSC_Monto_De_La_Cuota__c != null && a.FSC_Monto_De_La_Cuota__c > 0) {
			return fmtMoney(a.FSC_Monto_De_La_Cuota__c);
		}

		if (effectiveRate == null || effectiveRate <= 0) {
			return fmtMoney(amount / termMonths);
		}

		String formaPago = a.FSC_FormaPago__c == null ? '' : a.FSC_FormaPago__c.trim();
		if (formaPago.containsIgnoreCase('Capital al vencimiento')) {
			Decimal monthlyRate = (effectiveRate / 100.0) / 12.0;
			return fmtMoney(amount * monthlyRate);
		}

		Double r = (effectiveRate.doubleValue() / 100.0d) / 12.0d;
		Double baseVal = 1.0d + r;
		Double factor = Math.pow(baseVal, termMonths.doubleValue());
		Double installment = (amount.doubleValue() * r * factor) / (factor - 1.0d);
		return fmtMoney(Decimal.valueOf(installment));
	}

	private static String getPicklistLabel(Schema.SObjectField field, String value) {
		if (String.isBlank(value)) {
			return '';
		}
		for (Schema.PicklistEntry entry : field.getDescribe().getPicklistValues()) {
			if (entry.getValue() == value) {
				return entry.getLabel();
			}
		}
		return value;
	}

	private static String resolveCommitteeDecision(ResidentialLoanApplication application, String processStatus) {
		if (processStatus == 'Rejected') {
			return 'Rechazada';
		}
		if (processStatus == 'Approved') {
			return application.FSC_Aprobado_con_Condiciones__c == true ? 'Aprobada con condición' : 'Aprobada';
		}
		if (!String.isBlank(application.FSC_DecisionComite__c)) {
			return application.FSC_DecisionComite__c;
		}
		if (application.FSC_SolicitudAprobadaPorComite__c == true) {
			return application.FSC_Aprobado_con_Condiciones__c == true ? 'Aprobada con condición' : 'Aprobada';
		}
		return '';
	}

	private static String resolveSectionKey(String creditType, String recordTypeDeveloperName) {
		String source = nvl(creditType, '') + ' ' + nvl(recordTypeDeveloperName, '');
		String normalizedCreditType = source.trim().toUpperCase();

		if (normalizedCreditType.contains('HIPOTEC')) {
			return 'HIPOTECARIO';
		}
		if (normalizedCreditType.contains('VEHIC')) {
			return 'VEHICULAR';
		}
		if (normalizedCreditType.contains('CONSUMO')) {
			return 'CONSUMO';
		}
		return 'COMERCIAL';
	}

	private static Boolean isPymeCredit(String creditType, String recordTypeDeveloperName) {
		String source = nvl(creditType, '') + ' ' + nvl(recordTypeDeveloperName, '');
		String normalizedCreditType = source.trim().toUpperCase();
		return normalizedCreditType.contains('MIPYME') || normalizedCreditType.contains('PYME');
	}

	private static String resolveFacilityType(String creditType, String recordTypeDeveloperName, Boolean hasGuarantee) {
		String creditTypeSource = !String.isBlank(creditType) ? creditType : recordTypeDeveloperName;
		String normalizedCreditType = String.isBlank(creditTypeSource) ? '' : creditTypeSource.trim().toUpperCase();
		String facilityType;

		if (normalizedCreditType.contains('HIPOTEC')) {
			facilityType = 'Crédito Hipotecario';
		} else if (normalizedCreditType.contains('VEHIC')) {
			facilityType = 'Crédito Vehicular';
		} else if (normalizedCreditType.contains('MIPYME') || normalizedCreditType.contains('PYME')) {
			facilityType = 'Crédito PyMe';
		} else if (normalizedCreditType.contains('CONSUMO')) {
			facilityType = 'Crédito Consumo';
		} else {
			facilityType = String.isBlank(creditTypeSource) ? 'Crédito' : creditTypeSource.trim();
		}

		return facilityType + (hasGuarantee == true ? ' con garantía' : ' sin garantía');
	}

	private static Boolean isCoBorrowerRole(String applicantType) {
		if (String.isBlank(applicantType)) {
			return false;
		}
		String normalized = applicantType.trim().toLowerCase();
		return normalized.contains('co-deudor') || normalized.contains('codeudor');
	}

	private static String buildApplicantFullName(LoanApplicant applicant) {
		if (applicant == null) {
			return '';
		}
		List<String> parts = new List<String>();
		for (String val : new List<String>{
			applicant.FSC_Nombre__c,
			applicant.FSC_PrimerApellido__c,
			applicant.FSC_SegundoApellido__c
		}) {
			if (!String.isBlank(val)) {
				parts.add(val.trim());
			}
		}
		if (!parts.isEmpty()) {
			return String.join(parts, ' ');
		}
		return String.isBlank(applicant.Name) ? '' : applicant.Name.trim();
	}
}