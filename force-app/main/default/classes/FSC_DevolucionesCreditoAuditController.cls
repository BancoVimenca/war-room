/**
 * SOL-0391: Servicio y controlador de auditoría histórica de devoluciones
 * entre Análisis de Crédito y el Oficial de Negocios sobre ResidentialLoanApplication.
 *
 * Opera en without sharing de forma controlada únicamente para persistir y consultar
 * la bitácora de auditoría sin colisiones de visibilidad entre colas/roles, validando
 * previamente el acceso del usuario a la Solicitud de Crédito padre.
 */
public without sharing class FSC_DevolucionesCreditoAuditController {
	public static final String TIPO_DEVOLUCION = 'Devolución a Oficial de Negocio';
	public static final String TIPO_REENVIO = 'Reenvío a Análisis de Crédito';
	private static final String CATEGORIA_ANALISIS = 'Documentos para análisis';
	private static final String ESTADO_APROBADO = 'Aprobado';
	private static final Integer MAX_TEXT_LENGTH = 4000;

	private static final Map<String, String> ROL_POR_PERMISO = new Map<String, String>{
		'FSC_CP_Analista_Credito' => 'Analista de crédito',
		'FSC_CP_Supervisor' => 'Supervisor de crédito',
		'FSC_CP_Comite_Credito' => 'Comité de crédito',
		'FSC_CP_Oficial_Negocio' => 'Oficial de negocio',
		'FSC_CP_Administrador' => 'Administrador'
	};

	public class AuditSummaryDTO {
		@AuraEnabled
		public Integer totalDevoluciones = 0;
		@AuraEnabled
		public String ultimaDevolucionFormatted = '';
		@AuraEnabled
		public List<AuditItemDTO> items = new List<AuditItemDTO>();
	}

	public class AuditItemDTO {
		@AuraEnabled
		public Id id;
		@AuraEnabled
		public Integer numeroDevolucion;
		@AuraEnabled
		public String tipoEvento;
		@AuraEnabled
		public Boolean esDevolucion;
		@AuraEnabled
		public String tituloEvento;
		@AuraEnabled
		public Datetime fechaHora;
		@AuraEnabled
		public String fechaHoraFormatted;
		@AuraEnabled
		public String usuarioNombre;
		@AuraEnabled
		public String rolOrigen;
		@AuraEnabled
		public String comentarios;
		@AuraEnabled
		public String documentosPendientes;
	}

	public class ChecklistDocItemDTO {
		@AuraEnabled
		public Id joinId;
		@AuraEnabled
		public Integer nroDocumento;
		@AuraEnabled
		public String nombreDocumento;
		@AuraEnabled
		public Boolean noAplica;
		@AuraEnabled
		public String estadoRevision;
	}

	public class ReturnChecklistPreviewDTO {
		@AuraEnabled
		public Integer totalDocumentosAnalisis = 0;
		@AuraEnabled
		public Integer documentosAprobados = 0;
		@AuraEnabled
		public Integer documentosPendientesUObservados = 0;
		@AuraEnabled
		public Boolean todosAprobados = false;
		@AuraEnabled
		public List<ChecklistDocItemDTO> documentosAprobadosDetalle = new List<ChecklistDocItemDTO>();
	}

	/**
	 * Consulta el contador acumulado y el historial cronológico de devoluciones/reenvíos
	 * entre Analista y Oficial de Negocio para la solicitud indicada.
	 */
	@AuraEnabled(cacheable=true)
	public static AuditSummaryDTO getAuditHistory(Id residentialLoanApplicationId) {
		if (residentialLoanApplicationId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}
		validarLecturaSolicitud(residentialLoanApplicationId);

		ResidentialLoanApplication rla = [
			SELECT Id, FSC_CantidadDevolucionesAnalisis__c, FSC_FechaUltimaDevolucionAnalisis__c
			FROM ResidentialLoanApplication
			WHERE Id = :residentialLoanApplicationId
			LIMIT 1
		];

		List<FSC_HistorialDevolucionCredito__c> registros = [
			SELECT
				Id,
				FSC_NumeroDevolucion__c,
				FSC_TipoEvento__c,
				FSC_FechaHora__c,
				FSC_UsuarioEjecutor__c,
				FSC_UsuarioEjecutor__r.Name,
				FSC_RolOrigen__c,
				FSC_Comentarios__c,
				FSC_DocumentosPendientes__c,
				CreatedDate
			FROM FSC_HistorialDevolucionCredito__c
			WHERE FSC_SolicitudDeCredito__c = :residentialLoanApplicationId
			ORDER BY FSC_FechaHora__c DESC, CreatedDate DESC, Id DESC
			LIMIT 200
		];

		AuditSummaryDTO summary = new AuditSummaryDTO();
		Integer devolucionesContadas = 0;
		for (FSC_HistorialDevolucionCredito__c reg : registros) {
			Boolean esDevolucion = reg.FSC_TipoEvento__c != TIPO_REENVIO;
			if (esDevolucion) {
				devolucionesContadas++;
			}

			AuditItemDTO item = new AuditItemDTO();
			item.id = reg.Id;
			item.numeroDevolucion = reg.FSC_NumeroDevolucion__c == null ? null : Integer.valueOf(reg.FSC_NumeroDevolucion__c);
			item.tipoEvento = String.isBlank(reg.FSC_TipoEvento__c) ? TIPO_DEVOLUCION : reg.FSC_TipoEvento__c;
			item.esDevolucion = esDevolucion;
			if (item.tipoEvento == TIPO_DEVOLUCION) {
				item.tituloEvento = item.numeroDevolucion != null
					? 'Devolución #' + item.numeroDevolucion + ' a Oficial de Negocio'
					: TIPO_DEVOLUCION;
			} else if (item.tipoEvento == TIPO_REENVIO) {
				item.tituloEvento = item.numeroDevolucion != null
					? 'Reenvío #' + item.numeroDevolucion + ' a Análisis de Crédito'
					: TIPO_REENVIO;
			} else {
				item.tituloEvento = item.tipoEvento;
			}
			Datetime ts = reg.FSC_FechaHora__c != null ? reg.FSC_FechaHora__c : reg.CreatedDate;
			item.fechaHora = ts;
			item.fechaHoraFormatted = formatDateTime(ts);
			item.usuarioNombre = reg.FSC_UsuarioEjecutor__r != null ? reg.FSC_UsuarioEjecutor__r.Name : '';
			item.rolOrigen = String.isBlank(reg.FSC_RolOrigen__c) ? '' : reg.FSC_RolOrigen__c;
			item.comentarios = String.isBlank(reg.FSC_Comentarios__c) ? '' : reg.FSC_Comentarios__c;
			item.documentosPendientes = String.isBlank(reg.FSC_DocumentosPendientes__c) ? '' : reg.FSC_DocumentosPendientes__c;
			summary.items.add(item);
		}

		Integer contadorCampo = rla.FSC_CantidadDevolucionesAnalisis__c == null
			? 0
			: Integer.valueOf(rla.FSC_CantidadDevolucionesAnalisis__c);
		summary.totalDevoluciones = Math.max(contadorCampo, devolucionesContadas);
		summary.ultimaDevolucionFormatted = formatDateTime(rla.FSC_FechaUltimaDevolucionAnalisis__c);
		return summary;
	}

	/**
	 * Devuelve un resumen instantáneo del estado de los documentos de Análisis
	 * para reforzar el recordatorio preventivo cuando el Analista abre el modal de Devolución.
	 */
	@AuraEnabled
	public static ReturnChecklistPreviewDTO getReturnChecklistPreview(Id residentialLoanApplicationId) {
		if (residentialLoanApplicationId == null) {
			throw new AuraHandledException('Solicitud requerida.');
		}
		validarLecturaSolicitud(residentialLoanApplicationId);

		ReturnChecklistPreviewDTO preview = new ReturnChecklistPreviewDTO();
		for (FSC_SolicitudDeCreditoYChecklistDeDocs__c fila : [
			SELECT
				Id,
				FSC_EstadoRevision__c,
				FSC_NoAplica__c,
				FSC_Documento__r.FSC_NroDeDocumento__c,
				FSC_Documento__r.FSC_NombreDelDocumento__c
			FROM FSC_SolicitudDeCreditoYChecklistDeDocs__c
			WHERE
				FSC_SolicitudDeCredito__c = :residentialLoanApplicationId
				AND FSC_Documento__r.FSC_CategoriaDelDocumento__c = :CATEGORIA_ANALISIS
			ORDER BY FSC_Documento__r.FSC_NroDeDocumento__c ASC
		]) {
			preview.totalDocumentosAnalisis++;
			if (fila.FSC_EstadoRevision__c == ESTADO_APROBADO) {
				preview.documentosAprobados++;
				ChecklistDocItemDTO docItem = new ChecklistDocItemDTO();
				docItem.joinId = fila.Id;
				docItem.nroDocumento = fila.FSC_Documento__r.FSC_NroDeDocumento__c == null
					? null
					: Integer.valueOf(fila.FSC_Documento__r.FSC_NroDeDocumento__c);
				docItem.nombreDocumento = fila.FSC_Documento__r.FSC_NombreDelDocumento__c;
				docItem.noAplica = fila.FSC_NoAplica__c == true;
				docItem.estadoRevision = fila.FSC_EstadoRevision__c;
				preview.documentosAprobadosDetalle.add(docItem);
			} else {
				preview.documentosPendientesUObservados++;
			}
		}

		preview.todosAprobados = preview.totalDocumentosAnalisis > 0 && preview.documentosPendientesUObservados == 0;
		return preview;
	}

	/**
	 * Registra transaccionalmente una devolución desde Análisis de Crédito hacia el Oficial de Negocio,
	 * incrementando el contador en la solicitud y capturando la instantánea documental.
	 */
	public static Integer registrarDevolucionAOficial(
		Id residentialLoanApplicationId,
		String motivo,
		String permisoOrigen,
		Id ejecutorUserId
	) {
		if (residentialLoanApplicationId == null) {
			return 0;
		}

		ResidentialLoanApplication rla = [
			SELECT Id, FSC_CantidadDevolucionesAnalisis__c
			FROM ResidentialLoanApplication
			WHERE Id = :residentialLoanApplicationId
			FOR UPDATE
		];

		Integer conteoPrevio = rla.FSC_CantidadDevolucionesAnalisis__c == null
			? 0
			: Integer.valueOf(rla.FSC_CantidadDevolucionesAnalisis__c);
		Integer conteoRegistros = [
			SELECT COUNT()
			FROM FSC_HistorialDevolucionCredito__c
			WHERE FSC_SolicitudDeCredito__c = :residentialLoanApplicationId AND FSC_TipoEvento__c = :TIPO_DEVOLUCION
		];
		Integer nuevoNumero = Math.max(conteoPrevio, conteoRegistros) + 1;
		Datetime ahora = System.now();
		Id actorRealId = ejecutorUserId != null ? ejecutorUserId : UserInfo.getUserId();
		String rolLabel = ROL_POR_PERMISO.containsKey(permisoOrigen) ? ROL_POR_PERMISO.get(permisoOrigen) : 'Análisis de crédito';
		String detalleDocumentos = construirResumenDocumentosNoAprobados(residentialLoanApplicationId);

		insert new FSC_HistorialDevolucionCredito__c(
			FSC_SolicitudDeCredito__c = residentialLoanApplicationId,
			FSC_NumeroDevolucion__c = nuevoNumero,
			FSC_TipoEvento__c = TIPO_DEVOLUCION,
			FSC_FechaHora__c = ahora,
			FSC_UsuarioEjecutor__c = actorRealId,
			FSC_RolOrigen__c = rolLabel,
			FSC_Comentarios__c = String.isBlank(motivo) ? '' : motivo.trim().abbreviate(MAX_TEXT_LENGTH),
			FSC_DocumentosPendientes__c = detalleDocumentos
		);

		return nuevoNumero;
	}

	/**
	 * Si la solicitud ya tuvo devoluciones previas, registra el reenvío a Análisis por parte del Oficial
	 * para completar la trazabilidad de ida y vuelta en la auditoría.
	 */
	public static void registrarReenvioSiTuvoDevoluciones(Id residentialLoanApplicationId) {
		registrarReenvioSiTuvoDevoluciones(residentialLoanApplicationId, null);
	}

	public static void registrarReenvioSiTuvoDevoluciones(Id residentialLoanApplicationId, String comentarioOficial) {
		if (residentialLoanApplicationId == null) {
			return;
		}

		ResidentialLoanApplication rla = [
			SELECT Id, FSC_CantidadDevolucionesAnalisis__c
			FROM ResidentialLoanApplication
			WHERE Id = :residentialLoanApplicationId
			LIMIT 1
		];
		Integer cantidadDevoluciones = rla.FSC_CantidadDevolucionesAnalisis__c == null
			? 0
			: Integer.valueOf(rla.FSC_CantidadDevolucionesAnalisis__c);
		if (cantidadDevoluciones <= 0) {
			return;
		}

		String comentarioFinal = String.isNotBlank(comentarioOficial)
			? comentarioOficial.trim()
			: 'Documentación subsanada y reenviada a revisión de Análisis de Crédito.';
		if (comentarioFinal.length() > 32000) {
			comentarioFinal = comentarioFinal.substring(0, 32000);
		}

		insert new FSC_HistorialDevolucionCredito__c(
			FSC_SolicitudDeCredito__c = residentialLoanApplicationId,
			FSC_NumeroDevolucion__c = cantidadDevoluciones,
			FSC_TipoEvento__c = TIPO_REENVIO,
			FSC_FechaHora__c = System.now(),
			FSC_UsuarioEjecutor__c = UserInfo.getUserId(),
			FSC_RolOrigen__c = 'Oficial de negocio',
			FSC_Comentarios__c = comentarioFinal
		);
	}

	public static void registrarEventoAuditoria(Id residentialLoanApplicationId, String tipoEvento, String rolOrigen, String comentarios) {
		if (residentialLoanApplicationId == null || String.isBlank(tipoEvento)) {
			return;
		}
		String comentarioFinal = String.isNotBlank(comentarios) ? comentarios.trim() : tipoEvento;
		if (comentarioFinal.length() > 32000) {
			comentarioFinal = comentarioFinal.substring(0, 32000);
		}
		insert new FSC_HistorialDevolucionCredito__c(
			FSC_SolicitudDeCredito__c = residentialLoanApplicationId,
			FSC_NumeroDevolucion__c = 0,
			FSC_TipoEvento__c = tipoEvento,
			FSC_FechaHora__c = System.now(),
			FSC_UsuarioEjecutor__c = UserInfo.getUserId(),
			FSC_RolOrigen__c = String.isNotBlank(rolOrigen) ? rolOrigen : 'Sistema',
			FSC_Comentarios__c = comentarioFinal
		);
	}

	@TestVisible
	private static String construirResumenDocumentosNoAprobados(Id residentialLoanApplicationId) {
		List<String> lineas = new List<String>();
		for (FSC_SolicitudDeCreditoYChecklistDeDocs__c fila : [
			SELECT
				FSC_EstadoRevision__c,
				FSC_Comentario__c,
				FSC_Documento__r.FSC_NroDeDocumento__c,
				FSC_Documento__r.FSC_NombreDelDocumento__c
			FROM FSC_SolicitudDeCreditoYChecklistDeDocs__c
			WHERE
				FSC_SolicitudDeCredito__c = :residentialLoanApplicationId
				AND FSC_Documento__r.FSC_CategoriaDelDocumento__c = :CATEGORIA_ANALISIS
				AND FSC_EstadoRevision__c != :ESTADO_APROBADO
			ORDER BY FSC_Documento__r.FSC_NroDeDocumento__c ASC
		]) {
			String etiqueta = fila.FSC_Documento__r.FSC_NombreDelDocumento__c;
			if (fila.FSC_Documento__r.FSC_NroDeDocumento__c != null) {
				etiqueta = Integer.valueOf(fila.FSC_Documento__r.FSC_NroDeDocumento__c) + '. ' + etiqueta;
			}
			String linea = '• ' + etiqueta + ' [' + (String.isBlank(fila.FSC_EstadoRevision__c) ? 'Pendiente' : fila.FSC_EstadoRevision__c) + ']';
			if (!String.isBlank(fila.FSC_Comentario__c)) {
				linea += ': ' + fila.FSC_Comentario__c.trim();
			}
			lineas.add(linea);
		}
		if (lineas.isEmpty()) {
			return '';
		}
		return String.join(lineas, '\n').abbreviate(MAX_TEXT_LENGTH);
	}

	private static void validarLecturaSolicitud(Id residentialLoanApplicationId) {
		List<ResidentialLoanApplication> acceso = [
			SELECT Id
			FROM ResidentialLoanApplication
			WHERE Id = :residentialLoanApplicationId
			WITH USER_MODE
			LIMIT 1
		];
		if (acceso.isEmpty()) {
			throw new AuraHandledException('No tiene acceso a esta solicitud de crédito.');
		}
	}

	@TestVisible
	private static String formatDateTime(Datetime dt) {
		if (dt == null) {
			return '';
		}
		return dt.format('dd/MM/yyyy hh:mm a');
	}
}