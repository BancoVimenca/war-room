/**
 * SOL-0536: Orquestación integral del flujo paralelo Banca Seguro (Doble Intervención: Cotización y Aprobación)
 * + 2 Nuevas Etapas del Área Legal ('Indicación documental Legal' y 'Validación Legal Post-Firmas')
 * + Devolución granular por documento en Etapa 4
 * + Gobierno de Pagarés No Notariales por el Oficial de Negocio (ver, generar, editar y validar con bloqueo)
 * + Compuerta pre-desembolso de seguro aprobado y completado post-desembolso de fechas en pagarés.
 */
public inherited sharing class FSC_BancaSeguroLegalParaleloService {
	public static final String SUBESTADO_INDICACION_LEGAL = 'Indicación documental Legal';
	public static final String SUBESTADO_DOC_CONTRATOS = 'Documentación para contratos';
	public static final String SUBESTADO_GENERACION_PAGARES = 'Generación de pagarés y plantillas';
	public static final String SUBESTADO_GENERACION_CONTRATO = 'Generación de contrato';
	public static final String SUBESTADO_GESTIONAR_FIRMAS = 'Gestionar firmas';
	public static final String SUBESTADO_VALIDACION_POST_FIRMAS = 'Validación Legal Post-Firmas';
	public static final String SUBESTADO_DESEMBOLSO = 'Desembolso';
	public static final String SUBESTADO_ARCHIVO_CUSTODIA = 'Archivo y custodia';

	public static final String CAT_CONTRATO = 'Documentos para confección de contrato';
	public static final String CAT_DESEMBOLSO = 'Documentos para desembolso';
	public static final String CAT_BANCA_SEGURO = 'Documentos de Banca Seguro';

	public static final String SUBETAPA_BS_NO_APLICA = 'No aplica';
	public static final String SUBETAPA_BS_COTIZACION = 'Pendiente Cotización';
	public static final String SUBETAPA_BS_ELECCION = 'Pendiente Elección de Aseguradora';
	public static final String SUBETAPA_BS_APROBACION = 'En Revisión y Aprobación de Seguro';
	public static final String SUBETAPA_BS_APROBADO = 'Aprobado';
	public static final String SUBETAPA_BS_RECHAZADO = 'Rechazado';

	public static final String REQ_OBLIGATORIO = 'Obligatorio';
	public static final String REQ_OPCIONAL = 'Opcional';
	public static final String REQ_NO_APLICA = 'No aplica';

	public static final String AREA_LEGAL = 'Legal';
	public static final String AREA_CONTROL_DOCS = 'Control de Documentos';

	public static final String DOC_BS_COTIZACION = 'Cotización Banca Seguro';
	public static final String DOC_BS_ZIP_FORMULARIOS = 'Formularios de Aseguradoras (ZIP)';
	public static final String DOC_BS_FORMULARIO_COMPLETADO = 'Formulario de Aseguradora Completado';

	private static final String COLA_BANCA_SEGURO = 'FSC_ColaBancaSeguro';
	private static final String COLA_PAGARES = 'FSC_GestionDePagaresYContratos';
	private static final String PERMISO_ADMIN = 'FSC_CP_Administrador';
	private static final String PERMISO_BANCA_SEGURO = 'FSC_CP_BancaSeguro';
	private static final String PERMISO_SUPERVISOR = 'FSC_CP_Supervisor';
	private static final String PERMISO_SUPERVISOR_LEGAL = 'FSC_CP_Supervisor_Legal';
	private static final String PERMISO_OFICIAL = 'FSC_CP_Oficial_Negocio';

	@TestVisible
	private static Boolean testBypassPermissions = false;

	public static final List<String> ASEGURADORAS_FIJAS = new List<String>{
		'Seguros Crecer',
		'Seguros Universal',
		'Humano Seguros',
		'MAPFRE BHD Seguros',
		'La Colonial de Seguros',
		'Seguros Reservas',
		'Seguros Sura',
		'Seguros Pepín',
		'Otra - Endoso Externo'
	};

	// =========================================================================
	// 1. ELEGIBILIDAD BANCA SEGURO (Hipotecario, Vehículo y Consumo Hipotecario)
	// =========================================================================

	public static Set<Id> filtrarRequiereBancaSeguro(List<ResidentialLoanApplication> solicitudes) {
		Set<Id> resultado = new Set<Id>();
		if (solicitudes == null || solicitudes.isEmpty()) {
			return resultado;
		}
		Map<Id, Schema.RecordTypeInfo> rtById = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosById();
		List<ResidentialLoanApplication> consumos = new List<ResidentialLoanApplication>();
		for (ResidentialLoanApplication s : solicitudes) {
			if (s == null || s.RecordTypeId == null) {
				continue;
			}
			Schema.RecordTypeInfo rt = rtById.get(s.RecordTypeId);
			if (rt == null) {
				continue;
			}
			String devName = rt.getDeveloperName();
			if (devName == 'FSC_Solicitud_Credito_Hipotecario' || devName == 'FSC_Solicitud_Credito_Vehiculo') {
				if (s.Id != null) {
					resultado.add(s.Id);
				}
			} else if (devName == 'FSC_Solicitud_Credito_Consumo' && s.Id != null) {
				consumos.add(s);
			}
		}
		if (!consumos.isEmpty()) {
			Map<Id, FSC_ConsumoDocumentoResolver.ResolucionDocumento> resueltos = FSC_ConsumoDocumentoResolver.resolveAll(consumos);
			for (ResidentialLoanApplication c : consumos) {
				FSC_ConsumoDocumentoResolver.ResolucionDocumento doc = resueltos.get(c.Id);
				if (doc != null && doc.tipoGarantia == FSC_ConsumoDocumentoResolver.GARANTIA_HIPOTECARIA) {
					resultado.add(c.Id);
				}
			}
		}
		return resultado;
	}

	public static Boolean requiereBancaSeguro(ResidentialLoanApplication solicitud) {
		if (solicitud == null) {
			return false;
		}
		if (solicitud.Id != null) {
			return filtrarRequiereBancaSeguro(new List<ResidentialLoanApplication>{ solicitud }).contains(solicitud.Id);
		}
		if (solicitud.RecordTypeId == null) {
			return false;
		}
		Schema.RecordTypeInfo rt = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosById().get(solicitud.RecordTypeId);
		return rt != null &&
			(rt.getDeveloperName() == 'FSC_Solicitud_Credito_Hipotecario' || rt.getDeveloperName() == 'FSC_Solicitud_Credito_Vehiculo');
	}

	// =========================================================================
	// 2. CLASIFICACIÓN DE DOCUMENTOS DE DESEMBOLSO DE ÁREA LEGAL
	// =========================================================================

	public static Boolean esDocumentoDesembolsoLegal(FSC_ChecklistDocumentos__c doc) {
		if (doc == null || doc.FSC_CategoriaDelDocumento__c != CAT_DESEMBOLSO) {
			return false;
		}
		if (doc.FSC_AreaRevisora__c == AREA_LEGAL) {
			return true;
		}
		// Si el administrador clasificó explícitamente otra área distinta del default vacío, respetarla
		if (!String.isBlank(doc.FSC_AreaRevisora__c) && doc.FSC_AreaRevisora__c != AREA_CONTROL_DOCS) {
			return false;
		}
		// Fallback determinista por nombre cuando el registro de catálogo aún tiene el valor por defecto
		String norm = normalizarTexto(doc.FSC_NombreDelDocumento__c);
		if (
			norm.contains('AUTORIZACION DE DEBITO') ||
			norm.contains('SEGURO DE VIDA') ||
			norm.contains('SEGURO DE VEHICULO') ||
			norm.contains('APROBACION DEL SEGURO')
		) {
			return false;
		}
		return norm.contains('PAGARE') ||
			norm.contains('CONTRATO') ||
			norm.contains('PIGNORACION') ||
			norm.contains('TITULO') ||
			norm.contains('ACREEDOR') ||
			norm.contains('ESTADO JURIDICO') ||
			norm.contains('IMPUESTO A LA PROPIEDAD') ||
			norm.contains('(IPI)') ||
			norm.contains('CANCELACION DE HIPOTECA') ||
			norm.contains('DEUDA DE OTRO BANCO') ||
			norm.contains('BAJO COSTO') ||
			norm.contains('ACTA DE ASAMBLEA') ||
			norm.contains('MATRICULA ORIGINAL') ||
			norm.contains('CERTIFICADO DE DEPOSITO');
	}

	// =========================================================================
	// 3. PROVISIÓN IDEMPOTENTE DEL CATÁLOGO DE BANCA SEGURO
	// =========================================================================

	public static void asegurarCatalogoBancaSeguroGlobal() {
		List<String> tipos = new List<String>{
			'Solicitud de crédito hipotecario',
			'Solicitud de crédito vehicular',
			'Solicitud de crédito consumo con garantía hipotecaria'
		};
		for (String t : tipos) {
			asegurarCatalogoBancaSeguro(t);
		}
	}

	public static void asegurarCatalogoBancaSeguro(String tipoSolicitud) {
		if (String.isBlank(tipoSolicitud)) {
			return;
		}
		new OperacionesSinSharing().asegurarCatalogoBancaSeguroInterno(tipoSolicitud);
	}

	// =========================================================================
	// 4. HOOKS DE TRIGGER (ASIGNACIÓN PARALELA, SHARING, BLOQUEO Y POST-DESEMBOLSO)
	// =========================================================================

	public static void activarCarrilBancaSeguroYAsignaciones(
		List<ResidentialLoanApplication> nuevas,
		Map<Id, ResidentialLoanApplication> anteriores
	) {
		if (nuevas == null || nuevas.isEmpty()) {
			return;
		}
		Set<Id> conBancaSeguro = filtrarRequiereBancaSeguro(nuevas);
		Id randomBancaSeguro = null;
		Id randomLegal = null;
		Boolean buscoBs = false;
		Boolean buscoLegal = false;

		for (ResidentialLoanApplication rla : nuevas) {
			if (rla == null || rla.Status != 'En proceso') {
				continue;
			}
			ResidentialLoanApplication ant = anteriores == null ? null : anteriores.get(rla.Id);
			Boolean salioDeAnalisis =
				(ant == null || ant.FSC_Subestado__c == 'Análisis de crédito') &&
				rla.FSC_Subestado__c != 'Análisis de crédito' &&
				(rla.FSC_Subestado__c == SUBESTADO_INDICACION_LEGAL ||
				rla.FSC_Subestado__c == SUBESTADO_DOC_CONTRATOS ||
				rla.FSC_Subestado__c == SUBESTADO_GENERACION_PAGARES ||
				rla.FSC_Subestado__c == SUBESTADO_GENERACION_CONTRATO);

			Boolean antSinBancaSeguro =
				ant == null ||
				String.isBlank(ant.FSC_SubetapaBancaSeguro__c) ||
				ant.FSC_SubetapaBancaSeguro__c == SUBETAPA_BS_NO_APLICA;

			if (conBancaSeguro.contains(rla.Id) && rla.FSC_BancaSeguroAprobada__c != true) {
				if (
					(String.isBlank(rla.FSC_SubetapaBancaSeguro__c) || rla.FSC_SubetapaBancaSeguro__c == SUBETAPA_BS_NO_APLICA) &&
					salioDeAnalisis
				) {
					rla.FSC_SubetapaBancaSeguro__c = SUBETAPA_BS_COTIZACION;
				}
				if (
					rla.FSC_UsuarioBancaSeguro__c == null &&
					(rla.FSC_SubetapaBancaSeguro__c == SUBETAPA_BS_COTIZACION ||
					rla.FSC_SubetapaBancaSeguro__c == SUBETAPA_BS_APROBACION ||
					(salioDeAnalisis && antSinBancaSeguro))
				) {
					if (!buscoBs) {
						randomBancaSeguro = seleccionarUsuarioCola(COLA_BANCA_SEGURO);
						buscoBs = true;
					}
					if (randomBancaSeguro != null) {
						rla.FSC_UsuarioBancaSeguro__c = randomBancaSeguro;
					}
				}
			}

			if (
				(rla.FSC_Subestado__c == SUBESTADO_INDICACION_LEGAL || rla.FSC_Subestado__c == SUBESTADO_VALIDACION_POST_FIRMAS) &&
				rla.FSC_UsuarioPagaresYContratos__c == null
			) {
				if (!buscoLegal) {
					randomLegal = seleccionarUsuarioCola(COLA_PAGARES);
					buscoLegal = true;
				}
				if (randomLegal != null) {
					rla.FSC_UsuarioPagaresYContratos__c = randomLegal;
				}
			}
		}
	}

	public static void validarCompuertaSeguroYEstamparDesembolso(
		List<ResidentialLoanApplication> nuevas,
		Map<Id, ResidentialLoanApplication> anteriores
	) {
		if (nuevas == null || nuevas.isEmpty() || anteriores == null) {
			return;
		}
		Set<Id> conBancaSeguro = filtrarRequiereBancaSeguro(nuevas);
		for (ResidentialLoanApplication rla : nuevas) {
			ResidentialLoanApplication ant = anteriores.get(rla.Id);
			if (rla == null || ant == null) {
				continue;
			}
			Boolean entraADesembolso =
				(rla.FSC_Subestado__c == SUBESTADO_DESEMBOLSO && ant.FSC_Subestado__c != SUBESTADO_DESEMBOLSO) ||
				(rla.FSC_Desembolso_Realizado__c == true && ant.FSC_Desembolso_Realizado__c != true);
			if (entraADesembolso && conBancaSeguro.contains(rla.Id) && rla.FSC_BancaSeguroAprobada__c != true) {
				rla.addError(
					'No se puede avanzar a Desembolso hasta que Banca Seguro registre la aprobación final del seguro (2ª intervención).'
				);
				continue;
			}

			Boolean desembolsoCompletado =
				(ant.FSC_Subestado__c == SUBESTADO_DESEMBOLSO &&
				rla.FSC_Subestado__c != SUBESTADO_DESEMBOLSO &&
				rla.Status != 'Cerrada Perdida') ||
				(rla.FSC_Desembolso_Realizado__c == true && ant.FSC_Desembolso_Realizado__c != true) ||
				(rla.getPopulatedFieldsAsMap().get('FSC_DesembolsoAPIExitoso__c') == true &&
				ant.getPopulatedFieldsAsMap().get('FSC_DesembolsoAPIExitoso__c') != true);
			if (desembolsoCompletado && rla.FSC_FechaDesembolsoEfectivo__c == null) {
				rla.FSC_FechaDesembolsoEfectivo__c = Date.today();
				if (rla.FSC_FechaVencimiento__c == null) {
					Integer meses = rla.FSC_PlazoMesesAprobado__c != null
						? Integer.valueOf(rla.FSC_PlazoMesesAprobado__c)
						: (String.isBlank(rla.FSC_Plazo_meses__c) ? 0 : Integer.valueOf(rla.FSC_Plazo_meses__c));
					rla.FSC_FechaVencimiento__c = rla.FSC_FechaDesembolsoEfectivo__c.addMonths(meses);
				}
			}
		}
	}

	public static void compartirYProgramarPostUpdate(
		List<ResidentialLoanApplication> nuevas,
		Map<Id, ResidentialLoanApplication> anteriores
	) {
		if (nuevas == null || nuevas.isEmpty()) {
			return;
		}
		Map<Id, Set<Id>> sharesPorSolicitud = new Map<Id, Set<Id>>();
		Set<Id> regenerarFechasPagareIds = new Set<Id>();

		for (ResidentialLoanApplication rla : nuevas) {
			ResidentialLoanApplication ant = anteriores == null ? null : anteriores.get(rla.Id);
			Set<Id> usuarios = new Set<Id>();
			if (ant == null || ant.FSC_UsuarioBancaSeguro__c != rla.FSC_UsuarioBancaSeguro__c) {
				usuarios.add(rla.FSC_UsuarioBancaSeguro__c);
			}
			if (ant == null || ant.FSC_UsuarioPagaresYContratos__c != rla.FSC_UsuarioPagaresYContratos__c) {
				usuarios.add(rla.FSC_UsuarioPagaresYContratos__c);
			}
			usuarios.remove(null);
			usuarios.remove(rla.OwnerId);
			if (!usuarios.isEmpty()) {
				sharesPorSolicitud.put(rla.Id, usuarios);
			}

			if (
				ant != null &&
				ant.FSC_FechaDesembolsoEfectivo__c != rla.FSC_FechaDesembolsoEfectivo__c &&
				rla.FSC_FechaDesembolsoEfectivo__c != null
			) {
				regenerarFechasPagareIds.add(rla.Id);
			}
		}

		if (!sharesPorSolicitud.isEmpty()) {
			new OperacionesSinSharing().compartirSolicitudesLectura(sharesPorSolicitud);
		}
		if (!regenerarFechasPagareIds.isEmpty()) {
			FSC_RegenerarPagareComplementarioQbl.enqueueIfExists(regenerarFechasPagareIds);
		}
	}

	// =========================================================================
	// 5. CONTEXTO UNIFICADO PARA LWC (fsc_RlaAcciones & fsc_ChecklistDocs)
	// =========================================================================

	@AuraEnabled(cacheable=false)
	public static Map<String, Object> getParallelFlowContext(Id residentialLoanApplicationId) {
		if (residentialLoanApplicationId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}
		ResidentialLoanApplication rla = new OperacionesSinSharing().consultarSolicitudCompleta(residentialLoanApplicationId);
		Boolean esAdmin = esAdministrador();
		Boolean esOficial = esAdmin || rla.OwnerId == UserInfo.getUserId() || rla.CreatedById == UserInfo.getUserId();
		Boolean esLegalAsignado = esAdmin || FSC_RoleAuthorizationService.canManagePagares(rla.FSC_UsuarioPagaresYContratos__c);
		Boolean tienePermisoBs = esAdmin || testBypassPermissions || FeatureManagement.checkPermission(PERMISO_BANCA_SEGURO);
		Boolean esBancaSeguroAsignado =
			esAdmin ||
			(tienePermisoBs && (rla.FSC_UsuarioBancaSeguro__c == null || rla.FSC_UsuarioBancaSeguro__c == UserInfo.getUserId()));
		Boolean puedeReasignarLegal =
			esAdmin ||
			testBypassPermissions ||
			FeatureManagement.checkPermission(PERMISO_SUPERVISOR) ||
			FeatureManagement.checkPermission(PERMISO_SUPERVISOR_LEGAL);
		Boolean puedeReasignarBs = esAdmin || testBypassPermissions || FeatureManagement.checkPermission(PERMISO_SUPERVISOR);

		Boolean aplicaBs = requiereBancaSeguro(rla);
		if (aplicaBs) {
			String tipoSol = FSC_ChecklistDocsController.resolveTiposSolicitud(new List<ResidentialLoanApplication>{ rla }).get(rla.Id);
			asegurarCatalogoBancaSeguro(tipoSol);
		}

		Boolean esNotarial = FSC_DocumentoLegalService.esPagareNotarial(rla);
		Boolean pagareValidado = rla.FSC_PagareValidado__c == true || rla.FSC_PagareValidadoOficial__c == true;
		Id pagareVersionId = FSC_DocumentoLegalService.obtenerPagareIdEnFirmas(rla.Id);
		Boolean docsDesembolsoLegalCargados = verificarDocsDesembolsoLegal(rla, false);
		Boolean docsDesembolsoLegalAprobados = verificarDocsDesembolsoLegal(rla, true);

		List<Map<String, String>> opcionesAseguradora = new List<Map<String, String>>();
		for (String aseg : ASEGURADORAS_FIJAS) {
			opcionesAseguradora.add(new Map<String, String>{ 'label' => aseg, 'value' => aseg });
		}

		return new Map<String, Object>{
			'subestado' => rla.FSC_Subestado__c,
			'status' => rla.Status,
			'aplicaBancaSeguro' => aplicaBs,
			'subetapaBancaSeguro' => String.isBlank(rla.FSC_SubetapaBancaSeguro__c) ? SUBETAPA_BS_NO_APLICA : rla.FSC_SubetapaBancaSeguro__c,
			'bancaSeguroAprobada' => rla.FSC_BancaSeguroAprobada__c == true,
			'aseguradoraElegida' => rla.FSC_AseguradoraElegida__c,
			'opcionesAseguradora' => opcionesAseguradora,
			'usuarioBancaSeguroId' => rla.FSC_UsuarioBancaSeguro__c,
			'usuarioBancaSeguroName' => rla.FSC_UsuarioBancaSeguro__r != null ? rla.FSC_UsuarioBancaSeguro__r.Name : '',
			'usuarioLegalId' => rla.FSC_UsuarioPagaresYContratos__c,
			'usuarioLegalName' => rla.FSC_UsuarioPagaresYContratos__r != null ? rla.FSC_UsuarioPagaresYContratos__r.Name : '',
			'esOficial' => esOficial,
			'esLegalAsignado' => esLegalAsignado,
			'esBancaSeguroAsignado' => esBancaSeguroAsignado,
			'puedeReasignarLegal' => puedeReasignarLegal,
			'puedeReasignarBancaSeguro' => puedeReasignarBs,
			'indicacionLegalCompletada' => rla.FSC_IndicacionLegalCompletada__c == true,
			'esPagareNotarial' => esNotarial,
			'tienePagareGenerado' => pagareVersionId != null,
			'pagareVersionId' => pagareVersionId,
			'pagareValidadoOficial' => pagareValidado,
			'contratoValidado' => rla.FSC_ContratoValidado__c == true,
			'validacionPostFirmasAprobada' => rla.FSC_ValidacionLegalPostFirmasAprobada__c == true,
			'docsDesembolsoLegalCargados' => docsDesembolsoLegalCargados,
			'docsDesembolsoLegalAprobados' => docsDesembolsoLegalAprobados
		};
	}

	// =========================================================================
	// 6. ACCIONES ETAPA 2A: INDICACIÓN DOCUMENTAL LEGAL
	// =========================================================================

	@AuraEnabled
	public static void confirmarIndicacionDocumentalLegal(Id residentialLoanApplicationId, String instruccionAdicional) {
		ResidentialLoanApplication rla = new OperacionesSinSharing().consultarSolicitudCompleta(residentialLoanApplicationId);
		if (rla.Status != 'En proceso' || rla.FSC_Subestado__c != SUBESTADO_INDICACION_LEGAL) {
			throw new AuraHandledException('La solicitud ya no se encuentra en Indicación documental Legal.');
		}
		if (!esAdministrador() && !FSC_RoleAuthorizationService.canManagePagares(rla.FSC_UsuarioPagaresYContratos__c)) {
			throw new AuraHandledException('Solo el responsable asignado del Área Legal o un administrador puede confirmar los documentos.');
		}
		FSC_ChecklistDocsController.initAndGetRows(rla.Id);

		ResidentialLoanApplication upd = new ResidentialLoanApplication(
			Id = rla.Id,
			FSC_IndicacionLegalCompletada__c = true,
			FSC_Subestado__c = SUBESTADO_DOC_CONTRATOS
		);
		if (!String.isBlank(instruccionAdicional)) {
			String entrada = System.now().format('dd/MM/yyyy HH:mm') + ' - ' + UserInfo.getName() + ' (Indicación Legal):\n' + instruccionAdicional.trim();
			String historial = String.isBlank(rla.FSC_DocumentacionExtraContratos__c)
				? entrada
				: rla.FSC_DocumentacionExtraContratos__c + '\n\n' + entrada;
			upd.FSC_DocumentacionExtraContratos__c = historial.left(2000);
		}
		new OperacionesSinSharing().actualizarSolicitud(upd);

		FSC_DevolucionesCreditoAuditController.registrarEventoAuditoria(
			rla.Id,
			'Indicación Documental Legal',
			'Área Legal',
			String.isBlank(instruccionAdicional)
				? 'Área Legal definió los documentos obligatorios, opcionales y no aplicables para contrato.'
				: 'Área Legal definió documentos requeridos: ' + instruccionAdicional.trim()
		);
		notificarUsuario(
			rla.OwnerId,
			'Documentos requeridos para contrato indicados',
			'El Área Legal indicó la documentación requerida para confeccionar el contrato de la solicitud ' + rla.Name + '.',
			rla.Id
		);
	}

	// =========================================================================
	// 7. ACCIONES CARRIL PARALELO BANCA SEGURO (1ª VEZ, OFICIAL Y 2ª VEZ)
	// =========================================================================

	@AuraEnabled
	public static void confirmarCotizacionBancaSeguro(Id residentialLoanApplicationId) {
		ResidentialLoanApplication rla = new OperacionesSinSharing().consultarSolicitudCompleta(residentialLoanApplicationId);
		validarActorBancaSeguro(rla);
		if (!requiereBancaSeguro(rla)) {
			throw new AuraHandledException('Esta solicitud no requiere gestión de Banca Seguro.');
		}
		FSC_ChecklistDocsController.initAndGetRows(rla.Id);
		if (!tieneArchivoEnItemBancaSeguro(rla.Id, DOC_BS_COTIZACION)) {
			throw new AuraHandledException(
				'Debe cargar el documento "' + DOC_BS_COTIZACION + '" en la sección Documentos de Banca Seguro del Checklist antes de notificar al Oficial.'
			);
		}

		new OperacionesSinSharing().actualizarSolicitud(
			new ResidentialLoanApplication(
				Id = rla.Id,
				FSC_SubetapaBancaSeguro__c = SUBETAPA_BS_ELECCION,
				FSC_UsuarioBancaSeguro__c = rla.FSC_UsuarioBancaSeguro__c == null ? UserInfo.getUserId() : rla.FSC_UsuarioBancaSeguro__c
			)
		);
		FSC_DevolucionesCreditoAuditController.registrarEventoAuditoria(
			rla.Id,
			'Cotización Banca Seguro Cargada (1ª Intervención)',
			'Banca Seguro',
			'Banca Seguro cargó la cotización y habilitó la elección de aseguradora al Oficial de Negocio.'
		);
		notificarUsuario(
			rla.OwnerId,
			'Cotización Banca Seguro disponible',
			'Banca Seguro cargó la cotización y formularios en la solicitud ' + rla.Name + '. Presente al cliente y registre la aseguradora elegida.',
			rla.Id
		);
	}

	@AuraEnabled
	public static void registrarAseguradoraElegida(Id residentialLoanApplicationId, String aseguradora) {
		if (String.isBlank(aseguradora) || !ASEGURADORAS_FIJAS.contains(aseguradora.trim())) {
			throw new AuraHandledException('Seleccione una aseguradora válida del listado.');
		}
		ResidentialLoanApplication rla = new OperacionesSinSharing().consultarSolicitudCompleta(residentialLoanApplicationId);
		if (!esAdministrador() && rla.OwnerId != UserInfo.getUserId() && rla.CreatedById != UserInfo.getUserId()) {
			throw new AuraHandledException('Solo el Oficial de Negocio propietario/creador o un administrador puede registrar la aseguradora elegida.');
		}
		String elegida = aseguradora.trim();
		Id usuarioBs = rla.FSC_UsuarioBancaSeguro__c != null ? rla.FSC_UsuarioBancaSeguro__c : seleccionarUsuarioCola(COLA_BANCA_SEGURO);

		new OperacionesSinSharing().actualizarAseguradoraYSeguro(rla.Id, elegida, usuarioBs);

		FSC_DevolucionesCreditoAuditController.registrarEventoAuditoria(
			rla.Id,
			'Elección de Aseguradora por Cliente',
			'Oficial de Negocio',
			'Aseguradora seleccionada por el cliente: ' + elegida + '. Enviado a 2ª intervención de Banca Seguro para analíticas y aprobación.'
		);
		if (usuarioBs != null) {
			notificarUsuario(
				usuarioBs,
				'Aseguradora elegida por el cliente',
				'El Oficial registró la aseguradora "' + elegida + '" en la solicitud ' + rla.Name + '. Continúe con analíticas y aprobación del seguro.',
				rla.Id
			);
		}
	}

	@AuraEnabled
	public static void aprobarBancaSeguroParalelo(Id residentialLoanApplicationId, String comentario) {
		ResidentialLoanApplication rla = new OperacionesSinSharing().consultarSolicitudCompleta(residentialLoanApplicationId);
		validarActorBancaSeguro(rla);
		if (String.isBlank(rla.FSC_AseguradoraElegida__c) && rla.FSC_Subestado__c != 'Banca Seguro') {
			throw new AuraHandledException('El Oficial de Negocio debe registrar primero la aseguradora elegida por el cliente.');
		}

		// Retrocompatibilidad si venía de un ProcessInstance legado en subestado Banca Seguro
		aprobarProcessInstanceBancaSeguroSiExiste(rla.Id, comentario);

		ResidentialLoanApplication upd = new ResidentialLoanApplication(
			Id = rla.Id,
			FSC_BancaSeguroAprobada__c = true,
			FSC_SubetapaBancaSeguro__c = SUBETAPA_BS_APROBADO
		);
		if (rla.FSC_Subestado__c == 'Banca Seguro') {
			upd.FSC_Subestado__c = rla.FSC_IndicacionLegalCompletada__c == true ? SUBESTADO_DOC_CONTRATOS : SUBESTADO_INDICACION_LEGAL;
		}
		if (!String.isBlank(comentario)) {
			upd.FSC_ComentarioBancaSeguro__c = comentario.trim().left(2000);
		}
		new OperacionesSinSharing().actualizarSolicitud(upd);

		FSC_DevolucionesCreditoAuditController.registrarEventoAuditoria(
			rla.Id,
			'Aprobación Final Banca Seguro (2ª Intervención)',
			'Banca Seguro',
			String.isBlank(comentario) ? 'Seguro aprobado por Banca Seguro.' : 'Seguro aprobado: ' + comentario.trim()
		);
	}

	@AuraEnabled
	public static void rechazarBancaSeguroParalelo(Id residentialLoanApplicationId, String motivo, String comentario) {
		if (String.isBlank(motivo) || motivo.trim().length() > 255) {
			throw new AuraHandledException('Ingrese un motivo de hasta 255 caracteres.');
		}
		if (String.isBlank(comentario) || comentario.trim().length() > 2000) {
			throw new AuraHandledException('Ingrese un comentario de hasta 2.000 caracteres.');
		}
		ResidentialLoanApplication rla = new OperacionesSinSharing().consultarSolicitudCompleta(residentialLoanApplicationId);
		validarActorBancaSeguro(rla);

		rechazarProcessInstanceBancaSeguroSiExiste(rla.Id, motivo.trim() + ' - ' + comentario.trim());

		new OperacionesSinSharing().actualizarSolicitud(
			new ResidentialLoanApplication(
				Id = rla.Id,
				FSC_MotivoRechazoBancaSeguro__c = motivo.trim(),
				FSC_ComentarioBancaSeguro__c = comentario.trim(),
				FSC_BancaSeguroAprobada__c = false,
				FSC_SubetapaBancaSeguro__c = SUBETAPA_BS_RECHAZADO,
				FSC_Subestado__c = 'Rechazado por banca seguro',
				Status = 'Cerrada Perdida'
			)
		);
		FSC_DevolucionesCreditoAuditController.registrarEventoAuditoria(
			rla.Id,
			'Rechazo Banca Seguro',
			'Banca Seguro',
			motivo.trim() + ' - ' + comentario.trim()
		);
	}

	@AuraEnabled
	public static List<Map<String, String>> getUsuariosBancaSeguroParalelo() {
		if (!esAdministrador() && !testBypassPermissions && !FeatureManagement.checkPermission(PERMISO_SUPERVISOR)) {
			throw new AuraHandledException('Solo un Supervisor o Administrador puede reasignar Banca Seguro.');
		}
		return listarUsuariosDeCola(COLA_BANCA_SEGURO);
	}

	@AuraEnabled
	public static void reasignarBancaSeguroParalelo(Id residentialLoanApplicationId, Id nuevoUsuarioId) {
		if (residentialLoanApplicationId == null || nuevoUsuarioId == null) {
			throw new AuraHandledException('Solicitud y usuario destino son requeridos.');
		}
		if (!esAdministrador() && !testBypassPermissions && !FeatureManagement.checkPermission(PERMISO_SUPERVISOR)) {
			throw new AuraHandledException('Solo un Supervisor o Administrador puede reasignar Banca Seguro.');
		}
		new OperacionesSinSharing().actualizarSolicitud(
			new ResidentialLoanApplication(Id = residentialLoanApplicationId, FSC_UsuarioBancaSeguro__c = nuevoUsuarioId)
		);
		new OperacionesSinSharing().compartirSolicitudesLectura(
			new Map<Id, Set<Id>>{ residentialLoanApplicationId => new Set<Id>{ nuevoUsuarioId } }
		);
	}

	// =========================================================================
	// 8. DEVOLUCIÓN GRANULAR ETAPA 4 -> ETAPA 3 (CONSERVA APROBADOS)
	// =========================================================================

	@AuraEnabled
	public static void devolverDocumentacionContratosObservada(Id residentialLoanApplicationId, String comentarioGeneral) {
		ResidentialLoanApplication rla = new OperacionesSinSharing().consultarSolicitudCompleta(residentialLoanApplicationId);
		if (rla.Status != 'En proceso' || rla.FSC_Subestado__c != SUBESTADO_GENERACION_PAGARES) {
			throw new AuraHandledException('La solicitud debe estar en Generación de pagarés y plantillas para devolver con observaciones.');
		}
		if (!esAdministrador() && !FSC_RoleAuthorizationService.canManagePagares(rla.FSC_UsuarioPagaresYContratos__c)) {
			throw new AuraHandledException('Solo el responsable asignado del Área Legal o un administrador puede devolver la documentación.');
		}

		List<FSC_SolicitudDeCreditoYChecklistDeDocs__c> filasContrato = [
			SELECT Id, FSC_EstadoRevision__c, FSC_Comentario__c, FSC_Documento__r.FSC_NombreDelDocumento__c
			FROM FSC_SolicitudDeCreditoYChecklistDeDocs__c
			WHERE FSC_SolicitudDeCredito__c = :rla.Id AND FSC_Documento__r.FSC_CategoriaDelDocumento__c = :CAT_CONTRATO
		];
		Integer observados = 0;
		for (FSC_SolicitudDeCreditoYChecklistDeDocs__c fila : filasContrato) {
			if (fila.FSC_EstadoRevision__c == 'Observado') {
				if (String.isBlank(fila.FSC_Comentario__c)) {
					throw new AuraHandledException(
						'El documento observado "' + fila.FSC_Documento__r.FSC_NombreDelDocumento__c + '" requiere Comentario de validación.'
					);
				}
				observados++;
			}
		}
		if (observados == 0 && String.isBlank(comentarioGeneral)) {
			throw new AuraHandledException(
				'Marque al menos un documento como "Observado" en el Checklist (con su comentario) o ingrese una solicitud adicional de información.'
			);
		}

		ResidentialLoanApplication upd = new ResidentialLoanApplication(
			Id = rla.Id,
			FSC_Subestado__c = SUBESTADO_DOC_CONTRATOS,
			FSC_FechaPedidoDocsContratos__c = System.now()
		);
		if (!String.isBlank(comentarioGeneral)) {
			String entrada = System.now().format('dd/MM/yyyy HH:mm') + ' - ' + UserInfo.getName() + ':\n' + comentarioGeneral.trim();
			String historial = String.isBlank(rla.FSC_DocumentacionExtraContratos__c)
				? entrada
				: rla.FSC_DocumentacionExtraContratos__c + '\n\n' + entrada;
			upd.FSC_DocumentacionExtraContratos__c = historial.left(2000);
		}
		new OperacionesSinSharing().actualizarSolicitud(upd);

		String detalle = observados + ' documento(s) observado(s).' + (String.isBlank(comentarioGeneral) ? '' : ' Nota: ' + comentarioGeneral.trim());
		FSC_DevolucionesCreditoAuditController.registrarEventoAuditoria(
			rla.Id,
			'Devolución Documentos Contrato a Oficial',
			'Área Legal',
			detalle
		);
		notificarUsuario(
			rla.OwnerId,
			'Documentación de contrato observada por Legal',
			'El Área Legal devolvió la solicitud ' + rla.Name + ' con observaciones puntuales en Documentos para confección de contrato.',
			rla.Id
		);
	}

	// =========================================================================
	// 9. ETAPA 5: PAGARÉS NO NOTARIALES EN MANOS DEL OFICIAL (GENERAR / VALIDAR)
	// =========================================================================

	@AuraEnabled
	public static void generarPagareNoNotarialOficial(Id residentialLoanApplicationId) {
		ResidentialLoanApplication rla = new OperacionesSinSharing().consultarSolicitudCompleta(residentialLoanApplicationId);
		if (
			rla.Status != 'En proceso' ||
			(rla.FSC_Subestado__c != SUBESTADO_GENERACION_CONTRATO && rla.FSC_Subestado__c != SUBESTADO_GESTIONAR_FIRMAS)
		) {
			throw new AuraHandledException(
				'La solicitud debe estar en Generación de contrato o Gestionar firmas para generar el pagaré no notarial.'
			);
		}
		if (!esAdministrador() && rla.OwnerId != UserInfo.getUserId() && rla.CreatedById != UserInfo.getUserId()) {
			throw new AuraHandledException('Solo el Oficial de Negocio propietario/creador o un administrador puede generar este pagaré.');
		}
		if (FSC_DocumentoLegalService.esPagareNotarial(rla)) {
			throw new AuraHandledException('Los pagarés notariales son generados exclusivamente por el Área Legal.');
		}
		if (rla.FSC_PagareValidado__c == true || rla.FSC_PagareValidadoOficial__c == true) {
			throw new AuraHandledException('El pagaré ya fue validado y no admite regeneración manual.');
		}
		if (FSC_DocumentoLegalService.obtenerPagareIdEnFirmas(rla.Id) != null) {
			throw new AuraHandledException('El pagaré ya se encuentra generado. Puede revisarlo, editarlo o pulsar Validar pagaré.');
		}

		new OperacionesSinSharing().generarPdfPagareNoNotarial(rla);
	}

	@AuraEnabled
	public static void validarPagareNoNotarialOficial(Id residentialLoanApplicationId) {
		ResidentialLoanApplication rla = new OperacionesSinSharing().consultarSolicitudCompleta(residentialLoanApplicationId);
		if (
			rla.Status != 'En proceso' ||
			(rla.FSC_Subestado__c != SUBESTADO_GENERACION_CONTRATO && rla.FSC_Subestado__c != SUBESTADO_GESTIONAR_FIRMAS)
		) {
			throw new AuraHandledException(
				'La solicitud debe estar en Generación de contrato o Gestionar firmas para validar el pagaré.'
			);
		}
		if (!esAdministrador() && rla.OwnerId != UserInfo.getUserId() && rla.CreatedById != UserInfo.getUserId()) {
			throw new AuraHandledException('Solo el Oficial de Negocio propietario/creador o un administrador puede validar este pagaré.');
		}
		if (FSC_DocumentoLegalService.obtenerPagareIdEnFirmas(rla.Id) == null) {
			throw new AuraHandledException('Debe generar primero el pagaré antes de validarlo.');
		}

		Boolean yaEnFirmas = rla.FSC_Subestado__c == SUBESTADO_GESTIONAR_FIRMAS;
		new OperacionesSinSharing().actualizarSolicitud(
			new ResidentialLoanApplication(
				Id = rla.Id,
				FSC_Pagares_y_Plantillas_Generados__c = true,
				FSC_PagareValidado__c = true,
				FSC_PagareValidadoOficial__c = true,
				FSC_Subestado__c = SUBESTADO_GESTIONAR_FIRMAS
			)
		);
		FSC_DevolucionesCreditoAuditController.registrarEventoAuditoria(
			rla.Id,
			'Validación de Pagaré No Notarial',
			'Oficial de Negocio',
			yaEnFirmas
				? 'El Oficial de Negocio validó el pagaré no notarial (edición bloqueada) en Gestionar firmas.'
				: 'El Oficial de Negocio validó el pagaré no notarial (edición bloqueada) y avanzó a Gestionar firmas.'
		);
	}

	// =========================================================================
	// 10. ETAPA 7 NUEVA: VALIDACIÓN LEGAL POST-FIRMAS (SOLO DOCS DE ÁREA LEGAL)
	// =========================================================================

	public static Boolean verificarDocsDesembolsoLegal(ResidentialLoanApplication rla, Boolean exigirAprobado) {
		if (rla == null || rla.Id == null) {
			return false;
		}
		String tipo = FSC_ChecklistDocsController.resolveTiposSolicitud(new List<ResidentialLoanApplication>{ rla }).get(rla.Id);
		if (String.isBlank(tipo)) {
			return true;
		}
		List<FSC_ChecklistDocumentos__c> catalogoDesembolso = [
			SELECT Id, FSC_CategoriaDelDocumento__c, FSC_NombreDelDocumento__c, FSC_AreaRevisora__c
			FROM FSC_ChecklistDocumentos__c
			WHERE FSC_TipoDeSolicitudDeCredito__c = :tipo AND FSC_CategoriaDelDocumento__c = :CAT_DESEMBOLSO
		];
		Set<Id> docLegalIds = new Set<Id>();
		for (FSC_ChecklistDocumentos__c doc : catalogoDesembolso) {
			if (esDocumentoDesembolsoLegal(doc)) {
				docLegalIds.add(doc.Id);
			}
		}
		if (docLegalIds.isEmpty()) {
			return true;
		}

		Map<Id, FSC_SolicitudDeCreditoYChecklistDeDocs__c> filasPorDoc = new Map<Id, FSC_SolicitudDeCreditoYChecklistDeDocs__c>();
		Set<Id> joinIds = new Set<Id>();
		for (FSC_SolicitudDeCreditoYChecklistDeDocs__c fila : [
			SELECT Id, FSC_Documento__c, FSC_NoAplica__c, FSC_RequerimientoLegal__c, FSC_EstadoRevision__c
			FROM FSC_SolicitudDeCreditoYChecklistDeDocs__c
			WHERE FSC_SolicitudDeCredito__c = :rla.Id AND FSC_Documento__c IN :docLegalIds
		]) {
			filasPorDoc.put(fila.FSC_Documento__c, fila);
			joinIds.add(fila.Id);
		}
		Set<Id> conArchivo = new Set<Id>();
		if (!joinIds.isEmpty()) {
			for (ContentDocumentLink cdl : [SELECT LinkedEntityId FROM ContentDocumentLink WHERE LinkedEntityId IN :joinIds]) {
				conArchivo.add(cdl.LinkedEntityId);
			}
		}

		for (Id docId : docLegalIds) {
			FSC_SolicitudDeCreditoYChecklistDeDocs__c fila = filasPorDoc.get(docId);
			if (fila == null) {
				return false;
			}
			Boolean esExento = fila.FSC_NoAplica__c == true || fila.FSC_RequerimientoLegal__c == REQ_NO_APLICA;
			Boolean esOpcionalSinArchivo = fila.FSC_RequerimientoLegal__c == REQ_OPCIONAL && !conArchivo.contains(fila.Id);
			if (!esExento && !esOpcionalSinArchivo && !conArchivo.contains(fila.Id)) {
				return false;
			}
			if (exigirAprobado && !esExento && !esOpcionalSinArchivo && fila.FSC_EstadoRevision__c != 'Aprobado') {
				return false;
			}
		}
		return true;
	}

	@AuraEnabled
	public static void enviarAValidacionLegalPostFirmas(Id residentialLoanApplicationId) {
		ResidentialLoanApplication rla = new OperacionesSinSharing().consultarSolicitudCompleta(residentialLoanApplicationId);
		if (rla.Status != 'En proceso' || rla.FSC_Subestado__c != SUBESTADO_GESTIONAR_FIRMAS) {
			throw new AuraHandledException('La solicitud debe estar en Gestionar firmas para enviarse a Validación Legal Post-Firmas.');
		}
		if (!esAdministrador() && rla.OwnerId != UserInfo.getUserId() && rla.CreatedById != UserInfo.getUserId()) {
			throw new AuraHandledException('Solo el Oficial de Negocio o un administrador puede enviar a Validación Legal Post-Firmas.');
		}
		if (rla.FSC_Firma_completada__c != true) {
			throw new AuraHandledException('Debe completar primero la validación de firmas antes de enviar a revisión del Área Legal.');
		}
		FSC_ChecklistDocsController.initAndGetRows(rla.Id);
		if (!verificarDocsDesembolsoLegal(rla, false)) {
			throw new AuraHandledException(
				'Debe cargar (o marcar como No aplica) en la sección "Documentos para desembolso" del Checklist los documentos correspondientes al Área Legal antes de continuar. No se exige completar aún los documentos de otras áreas.'
			);
		}

		Id responsableLegal = rla.FSC_UsuarioPagaresYContratos__c != null
			? rla.FSC_UsuarioPagaresYContratos__c
			: seleccionarUsuarioCola(COLA_PAGARES);
		new OperacionesSinSharing().actualizarSolicitud(
			new ResidentialLoanApplication(
				Id = rla.Id,
				FSC_UsuarioPagaresYContratos__c = responsableLegal,
				FSC_Subestado__c = SUBESTADO_VALIDACION_POST_FIRMAS
			)
		);
		FSC_DevolucionesCreditoAuditController.registrarEventoAuditoria(
			rla.Id,
			'Envío a Validación Legal Post-Firmas',
			'Oficial de Negocio',
			'Firmas completadas y documentación de desembolso de ámbito Legal remitida para validación.'
		);
	}

	@AuraEnabled
	public static void aprobarValidacionLegalPostFirmas(Id residentialLoanApplicationId, String comentario) {
		ResidentialLoanApplication rla = new OperacionesSinSharing().consultarSolicitudCompleta(residentialLoanApplicationId);
		if (rla.Status != 'En proceso' || rla.FSC_Subestado__c != SUBESTADO_VALIDACION_POST_FIRMAS) {
			throw new AuraHandledException('La solicitud ya no se encuentra en Validación Legal Post-Firmas.');
		}
		if (!esAdministrador() && !FSC_RoleAuthorizationService.canManagePagares(rla.FSC_UsuarioPagaresYContratos__c)) {
			throw new AuraHandledException('Solo el responsable asignado del Área Legal o un administrador puede aprobar esta validación.');
		}
		FSC_ChecklistDocsController.initAndGetRows(rla.Id);
		if (!verificarDocsDesembolsoLegal(rla, true)) {
			throw new AuraHandledException(
				'Debe marcar como "Aprobado" todos los documentos de desembolso correspondientes al Área Legal (no se requiere aprobar los de otras áreas).'
			);
		}

		String siguienteEtapa = FSC_GarantiaFormalizacionService.resolverSubestadoPosteriorAFirmas(new Set<Id>{ rla.Id }).get(rla.Id);
		new OperacionesSinSharing().actualizarSolicitud(
			new ResidentialLoanApplication(
				Id = rla.Id,
				FSC_ValidacionLegalPostFirmasAprobada__c = true,
				FSC_Subestado__c = siguienteEtapa
			)
		);
		FSC_DevolucionesCreditoAuditController.registrarEventoAuditoria(
			rla.Id,
			'Aprobación Validación Legal Post-Firmas',
			'Área Legal',
			String.isBlank(comentario)
				? 'Área Legal aprobó los documentos firmados y de desembolso de su competencia. Avanza a ' + siguienteEtapa + '.'
				: comentario.trim()
		);
	}

	@AuraEnabled
	public static void devolverValidacionLegalPostFirmas(Id residentialLoanApplicationId, String comentario) {
		ResidentialLoanApplication rla = new OperacionesSinSharing().consultarSolicitudCompleta(residentialLoanApplicationId);
		if (rla.Status != 'En proceso' || rla.FSC_Subestado__c != SUBESTADO_VALIDACION_POST_FIRMAS) {
			throw new AuraHandledException('La solicitud ya no se encuentra en Validación Legal Post-Firmas.');
		}
		if (!esAdministrador() && !FSC_RoleAuthorizationService.canManagePagares(rla.FSC_UsuarioPagaresYContratos__c)) {
			throw new AuraHandledException('Solo el responsable asignado del Área Legal o un administrador puede devolver esta etapa.');
		}

		List<FSC_SolicitudDeCreditoYChecklistDeDocs__c> filasDesembolso = [
			SELECT
				Id,
				FSC_EstadoRevision__c,
				FSC_Comentario__c,
				FSC_Documento__c,
				FSC_Documento__r.FSC_CategoriaDelDocumento__c,
				FSC_Documento__r.FSC_NombreDelDocumento__c,
				FSC_Documento__r.FSC_AreaRevisora__c
			FROM FSC_SolicitudDeCreditoYChecklistDeDocs__c
			WHERE FSC_SolicitudDeCredito__c = :rla.Id AND FSC_Documento__r.FSC_CategoriaDelDocumento__c = :CAT_DESEMBOLSO
		];
		Integer observadosLegal = 0;
		for (FSC_SolicitudDeCreditoYChecklistDeDocs__c fila : filasDesembolso) {
			if (!esDocumentoDesembolsoLegal(fila.FSC_Documento__r)) {
				continue;
			}
			if (fila.FSC_EstadoRevision__c == 'Observado') {
				if (String.isBlank(fila.FSC_Comentario__c)) {
					throw new AuraHandledException(
						'El documento observado "' + fila.FSC_Documento__r.FSC_NombreDelDocumento__c + '" requiere Comentario de validación.'
					);
				}
				observadosLegal++;
			}
		}
		if (observadosLegal == 0 && String.isBlank(comentario)) {
			throw new AuraHandledException(
				'Marque al menos un documento de desembolso de Área Legal como "Observado" (con comentario) o indique el motivo de devolución.'
			);
		}

		new OperacionesSinSharing().actualizarSolicitud(
			new ResidentialLoanApplication(
				Id = rla.Id,
				FSC_ValidacionLegalPostFirmasAprobada__c = false,
				FSC_Subestado__c = SUBESTADO_GESTIONAR_FIRMAS
			)
		);
		String resumen = observadosLegal + ' documento(s) Legal observado(s).' + (String.isBlank(comentario) ? '' : ' Motivo: ' + comentario.trim());
		FSC_DevolucionesCreditoAuditController.registrarEventoAuditoria(
			rla.Id,
			'Devolución Validación Legal Post-Firmas',
			'Área Legal',
			resumen
		);
		notificarUsuario(
			rla.OwnerId,
			'Observaciones en Validación Legal Post-Firmas',
			'El Área Legal devolvió la solicitud ' + rla.Name + ' a Gestionar firmas para subsanar observaciones.',
			rla.Id
		);
	}

	// =========================================================================
	// UTILIDADES INTERNAS Y SUBCLASE CONTROLADA WITHOUT SHARING
	// =========================================================================

	private static Boolean esAdministrador() {
		return testBypassPermissions || FeatureManagement.checkPermission(PERMISO_ADMIN);
	}

	private static void validarActorBancaSeguro(ResidentialLoanApplication rla) {
		Boolean tienePermiso = esAdministrador() || FeatureManagement.checkPermission(PERMISO_BANCA_SEGURO);
		Boolean esAsignado = esAdministrador() || rla.FSC_UsuarioBancaSeguro__c == null || rla.FSC_UsuarioBancaSeguro__c == UserInfo.getUserId();
		if (!tienePermiso || !esAsignado) {
			throw new AuraHandledException('Solo el responsable asignado de Banca Seguro o un administrador puede ejecutar esta acción.');
		}
	}

	private static Boolean tieneArchivoEnItemBancaSeguro(Id solicitudId, String nombreDocumento) {
		Set<Id> joinIdsCoincidentes = new Set<Id>();
		for (FSC_SolicitudDeCreditoYChecklistDeDocs__c fila : [
			SELECT Id, FSC_Documento__r.FSC_NombreDelDocumento__c
			FROM FSC_SolicitudDeCreditoYChecklistDeDocs__c
			WHERE FSC_SolicitudDeCredito__c = :solicitudId AND FSC_Documento__r.FSC_CategoriaDelDocumento__c = :CAT_BANCA_SEGURO
		]) {
			if (fila.FSC_Documento__r.FSC_NombreDelDocumento__c == nombreDocumento) {
				joinIdsCoincidentes.add(fila.Id);
			}
		}
		if (joinIdsCoincidentes.isEmpty()) {
			return false;
		}
		return ![SELECT Id FROM ContentDocumentLink WHERE LinkedEntityId IN :joinIdsCoincidentes LIMIT 1].isEmpty();
	}

	public static Id seleccionarUsuarioCola(String colaDeveloperName) {
		List<Group> colas = [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName = :colaDeveloperName LIMIT 1];
		if (colas.isEmpty()) {
			return null;
		}
		Set<Id> miembros = FSC_RandomQueueApproverAction.collectCandidatePrincipalIds(colas[0].Id);
		if (miembros.isEmpty()) {
			return null;
		}
		List<User> activos = [SELECT Id FROM User WHERE Id IN :miembros AND IsActive = TRUE ORDER BY Id];
		if (activos.isEmpty()) {
			return null;
		}
		Integer idx = Math.mod(Math.abs(Crypto.getRandomInteger()), activos.size());
		return activos[idx].Id;
	}

	private static List<Map<String, String>> listarUsuariosDeCola(String colaDeveloperName) {
		List<Map<String, String>> opciones = new List<Map<String, String>>();
		List<Group> colas = [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName = :colaDeveloperName LIMIT 1];
		if (colas.isEmpty()) {
			return opciones;
		}
		Set<Id> miembros = FSC_RandomQueueApproverAction.collectCandidatePrincipalIds(colas[0].Id);
		for (User u : [SELECT Id, Name FROM User WHERE Id IN :miembros AND IsActive = TRUE ORDER BY Name]) {
			opciones.add(new Map<String, String>{ 'label' => u.Name, 'value' => u.Id });
		}
		return opciones;
	}

	private static void aprobarProcessInstanceBancaSeguroSiExiste(Id rlaId, String comentario) {
		List<ProcessInstanceWorkitem> items = [
			SELECT Id
			FROM ProcessInstanceWorkitem
			WHERE ProcessInstance.TargetObjectId = :rlaId AND ProcessInstance.Status = 'Pending' AND ProcessInstance.ProcessDefinition.DeveloperName = 'FSC_BancaSeguro'
			LIMIT 1
		];
		if (!items.isEmpty()) {
			Approval.ProcessWorkitemRequest req = new Approval.ProcessWorkitemRequest();
			req.setWorkitemId(items[0].Id);
			req.setAction('Approve');
			req.setComments(String.isBlank(comentario) ? 'Aprobado por Banca Seguro.' : comentario.trim());
			Approval.process(req);
		}
	}

	private static void rechazarProcessInstanceBancaSeguroSiExiste(Id rlaId, String comentario) {
		List<ProcessInstanceWorkitem> items = [
			SELECT Id
			FROM ProcessInstanceWorkitem
			WHERE ProcessInstance.TargetObjectId = :rlaId AND ProcessInstance.Status = 'Pending' AND ProcessInstance.ProcessDefinition.DeveloperName = 'FSC_BancaSeguro'
			LIMIT 1
		];
		if (!items.isEmpty()) {
			Approval.ProcessWorkitemRequest req = new Approval.ProcessWorkitemRequest();
			req.setWorkitemId(items[0].Id);
			req.setAction('Reject');
			req.setComments(comentario);
			Approval.process(req);
		}
	}

	private static void notificarUsuario(Id destinatarioId, String titulo, String mensaje, Id targetId) {
		if (destinatarioId == null) {
			return;
		}
		try {
			List<CustomNotificationType> tipos = [
				SELECT Id
				FROM CustomNotificationType
				WHERE DeveloperName IN ('FSC_DevolucionNegocio', 'Notificacion_Asignacion_Casos')
				LIMIT 1
			];
			if (!tipos.isEmpty()) {
				Messaging.CustomNotification notif = new Messaging.CustomNotification();
				notif.setTitle(titulo);
				notif.setBody(mensaje);
				notif.setNotificationTypeId(tipos[0].Id);
				notif.setTargetId(targetId);
				notif.send(new Set<String>{ String.valueOf(destinatarioId) });
			}
		} catch (Exception ignored) {
		}
	}

	private static String normalizarTexto(String valor) {
		if (String.isBlank(valor)) {
			return '';
		}
		return valor.trim()
			.toUpperCase()
			.replace('Á', 'A')
			.replace('É', 'E')
			.replace('Í', 'I')
			.replace('Ó', 'O')
			.replace('Ú', 'U');
	}

	private without sharing class OperacionesSinSharing {
		public ResidentialLoanApplication consultarSolicitudCompleta(Id solicitudId) {
			List<ResidentialLoanApplication> lista = [
				SELECT
					Id,
					Name,
					OwnerId,
					CreatedById,
					RecordTypeId,
					RecordType.DeveloperName,
					Status,
					FSC_Subestado__c,
					FSC_SubetapaBancaSeguro__c,
					FSC_AseguradoraElegida__c,
					FSC_BancaSeguroAprobada__c,
					FSC_IndicacionLegalCompletada__c,
					FSC_Pagares_y_Plantillas_Generados__c,
					FSC_PagareValidado__c,
					FSC_PagareValidadoOficial__c,
					FSC_ContratoValidado__c,
					FSC_Firma_completada__c,
					FSC_ValidacionLegalPostFirmasAprobada__c,
					FSC_RequiereContratoPagareNotarial__c,
					FSC_Excepcion_Contrato_Notarial__c,
					FSC_Monto__c,
					FSC_MontoAprobado__c,
					FSC_Plazo_meses__c,
					FSC_PlazoMesesAprobado__c,
					FSC_TasaInteres__c,
					FSC_TasaInteresAprobada__c,
					FSC_Aprobado_con_Condiciones__c,
					FSC_SolicitudAprobadaPorComite__c,
					FSC_DocumentacionExtraContratos__c,
					FSC_FechaPedidoDocsContratos__c,
					FSC_UsuarioBancaSeguro__c,
					FSC_UsuarioBancaSeguro__r.Name,
					FSC_UsuarioPagaresYContratos__c,
					FSC_UsuarioPagaresYContratos__r.Name,
					Account.Name
				FROM ResidentialLoanApplication
				WHERE Id = :solicitudId
				LIMIT 1
			];
			if (lista.isEmpty()) {
				throw new AuraHandledException('No se encontró la solicitud de crédito.');
			}
			return lista[0];
		}

		public void actualizarSolicitud(ResidentialLoanApplication upd) {
			FSC_CreditoAprobadoLockService.iniciarProcesoPostAprobacion();
			try {
				update upd;
			} finally {
				FSC_CreditoAprobadoLockService.finalizarProcesoPostAprobacion();
			}
		}

		public void actualizarAseguradoraYSeguro(Id rlaId, String aseguradora, Id usuarioBs) {
			FSC_CreditoAprobadoLockService.iniciarProcesoPostAprobacion();
			try {
				update new ResidentialLoanApplication(
					Id = rlaId,
					FSC_AseguradoraElegida__c = aseguradora,
					FSC_SubetapaBancaSeguro__c = SUBETAPA_BS_APROBACION,
					FSC_UsuarioBancaSeguro__c = usuarioBs
				);
				List<FSC_Seguro__c> seguros = [
					SELECT Id, FSC_Aseguradora_Contrato__c
					FROM FSC_Seguro__c
					WHERE FSC_Residential_Loan_Application__c = :rlaId
				];
				if (!seguros.isEmpty()) {
					for (FSC_Seguro__c seg : seguros) {
						seg.FSC_Aseguradora_Contrato__c = aseguradora;
					}
					update seguros;
				}
			} finally {
				FSC_CreditoAprobadoLockService.finalizarProcesoPostAprobacion();
			}
		}

		public void compartirSolicitudesLectura(Map<Id, Set<Id>> destinatariosPorSolicitud) {
			Set<Id> todosUsuarios = new Set<Id>();
			for (Set<Id> s : destinatariosPorSolicitud.values()) {
				todosUsuarios.addAll(s);
			}
			todosUsuarios.remove(null);
			if (todosUsuarios.isEmpty()) {
				return;
			}
			Map<Id, User> activos = new Map<Id, User>([SELECT Id FROM User WHERE Id IN :todosUsuarios AND IsActive = TRUE]);
			Set<String> existentes = new Set<String>();
			for (ResidentialLoanApplicationShare sh : [
				SELECT ParentId, UserOrGroupId
				FROM ResidentialLoanApplicationShare
				WHERE ParentId IN :destinatariosPorSolicitud.keySet() AND UserOrGroupId IN :todosUsuarios
			]) {
				existentes.add(sh.ParentId + ':' + sh.UserOrGroupId);
			}
			List<ResidentialLoanApplicationShare> nuevos = new List<ResidentialLoanApplicationShare>();
			for (Id rlaId : destinatariosPorSolicitud.keySet()) {
				for (Id uId : destinatariosPorSolicitud.get(rlaId)) {
					if (uId != null && activos.containsKey(uId) && !existentes.contains(rlaId + ':' + uId)) {
						nuevos.add(
							new ResidentialLoanApplicationShare(
								ParentId = rlaId,
								UserOrGroupId = uId,
								AccessLevel = 'Read',
								RowCause = 'Manual'
							)
						);
					}
				}
			}
			if (!nuevos.isEmpty()) {
				Database.insert(nuevos, false);
			}
		}

		public void asegurarCatalogoBancaSeguroInterno(String tipoSolicitud) {
			Set<String> existentes = new Set<String>();
			for (FSC_ChecklistDocumentos__c doc : [
				SELECT FSC_NombreDelDocumento__c
				FROM FSC_ChecklistDocumentos__c
				WHERE FSC_TipoDeSolicitudDeCredito__c = :tipoSolicitud AND FSC_CategoriaDelDocumento__c = :CAT_BANCA_SEGURO
			]) {
				existentes.add(doc.FSC_NombreDelDocumento__c);
			}
			List<FSC_ChecklistDocumentos__c> insertar = new List<FSC_ChecklistDocumentos__c>();
			List<String> requeridos = new List<String>{ DOC_BS_COTIZACION, DOC_BS_ZIP_FORMULARIOS, DOC_BS_FORMULARIO_COMPLETADO };
			for (Integer i = 0; i < requeridos.size(); i++) {
				String nombre = requeridos[i];
				if (!existentes.contains(nombre)) {
					insertar.add(
						new FSC_ChecklistDocumentos__c(
							FSC_TipoDeSolicitudDeCredito__c = tipoSolicitud,
							FSC_CategoriaDelDocumento__c = CAT_BANCA_SEGURO,
							FSC_NroDeDocumento__c = 90 + i + 1,
							FSC_NombreDelDocumento__c = nombre,
							FSC_AreaRevisora__c = 'Banca Seguro'
						)
					);
				}
			}
			if (!insertar.isEmpty()) {
				insert insertar;
			}
		}

		public void generarPdfPagareNoNotarial(ResidentialLoanApplication rla) {
			String codigoPagare = FSC_ConsumoDocumentoResolver.PAGARE_COMPLEMENTARIO;
			if (rla.RecordType.DeveloperName == 'FSC_Solicitud_Credito_Consumo') {
				codigoPagare = FSC_ConsumoDocumentoResolver.resolve(rla.Id).codigoPagare;
			}
			PageReference pr = (codigoPagare == FSC_ConsumoDocumentoResolver.PAGARE_SIMPLE ||
				codigoPagare == FSC_ConsumoDocumentoResolver.PAGARE_SIMPLE_FIADOR)
				? Page.FSC_PagareConsumoSimplePDF
				: Page.FSC_PagareComercialComplementarioPDF;
			pr.getParameters().put('id', String.valueOf(rla.Id));

			Blob pdfBlob = Test.isRunningTest() ? Blob.valueOf('TEST PDF PAGARE OFICIAL') : pr.getContentAsPDF();
			if (pdfBlob == null || pdfBlob.size() == 0) {
				throw new AuraHandledException('El PDF del pagaré se generó vacío.');
			}
			String prefijo = codigoPagare == FSC_ConsumoDocumentoResolver.PAGARE_SIMPLE_FIADOR
				? 'Pagare Individual con Fiador'
				: codigoPagare == FSC_ConsumoDocumentoResolver.PAGARE_SIMPLE
						? 'Pagare Individual'
						: 'Pagare Complementario';
			String nombreCliente = (rla.Account != null && !String.isBlank(rla.Account.Name)) ? rla.Account.Name : 'Sin Nombre';
			String titulo = prefijo + ' ' + nombreCliente + ' ' + System.now().format('yyyy-MM-dd-HH-mm-ss');

			ContentVersion cv = new ContentVersion(
				Title = titulo,
				PathOnClient = titulo + '.pdf',
				VersionData = pdfBlob,
				FirstPublishLocationId = rla.Id,
				FSC_EnviarDocumento__c = true,
				FSC_ContenidoLegal__c = FSC_DocumentoLegalService.capturar(pr, FSC_DocumentoLegalService.PAGARE)
			);
			insert cv;

			ResidentialLoanApplication upd = new ResidentialLoanApplication(
				Id = rla.Id,
				FSC_Pagares_y_Plantillas_Generados__c = true
			);
			if (rla.FSC_Aprobado_con_Condiciones__c != true && rla.FSC_SolicitudAprobadaPorComite__c != true) {
				upd.FSC_MontoAprobado__c = rla.FSC_Monto__c;
				upd.FSC_PlazoMesesAprobado__c = rla.FSC_Plazo_meses__c == null ? null : Integer.valueOf(rla.FSC_Plazo_meses__c);
				upd.FSC_TasaInteresAprobada__c = rla.FSC_TasaInteres__c;
			}
			actualizarSolicitud(upd);
		}
	}
}
