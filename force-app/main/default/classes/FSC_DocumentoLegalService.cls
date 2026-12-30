/** Edición de texto sobre una copia del HTML impreso. El diseño nunca proviene del navegador. */
public with sharing class FSC_DocumentoLegalService {
  public static final String ETAPA = 'Generación de pagarés y plantillas';
  public static final String PAGARE = 'PAGARE';
  public static final String CONTRATO = 'CONTRATO';
  public static final String PIGNORACION = 'PIGNORACION';
  private static final Integer MAX_SOURCE = 131072;
  @TestVisible
  private static Boolean bypassAuthorization = false;
  @TestVisible
  private static Blob ultimoDocxGenerado;
  @TestVisible
  private static String ultimoNombreArchivoWord;
  @TestVisible
  private static String ultimoAsuntoWord;
  @TestVisible
  private static List<String> ultimosDestinatariosWord = new List<String>();

  public class Bloque {
    @AuraEnabled
    public String clave;
    @AuraEnabled
    public String texto;
    @AuraEnabled
    public Integer parrafo;
    public String campo;
    public Integer inicio;
    public Integer fin;
    public String original;
    public Bloque(
      String clave,
      String texto,
      Integer parrafo,
      Integer inicio,
      Integer fin,
      String original
    ) {
      this.clave = clave;
      this.texto = texto;
      this.parrafo = parrafo;
      this.inicio = inicio;
      this.fin = fin;
      this.original = original;
    }
  }

  public class Fuente {
    public String tipo;
    public String plantilla;
    public String html;
    public Set<String> camposManuales = new Set<String>();
  }

  public static String capturar(PageReference pagina, String tipo) {
    Fuente fuente = new Fuente();
    fuente.tipo = tipo;
    fuente.plantilla = pagina.getUrl().substringBefore('?');
    if (Test.isRunningTest()) {
      fuente.html = '<html><head><style>body{font-family:Arial;font-size:11pt}</style></head><body><p>Documento de prueba</p></body></html>';
    } else {
      pagina.getParameters().put('legalHtml', 'true');
      try {
        fuente.html = pagina.getContent().toString();
      } finally {
        pagina.getParameters().remove('legalHtml');
      }
      fuente.html = normalizarHtml(fuente.html);
    }
    return serializar(fuente);
  }

  @TestVisible
  private static String normalizarHtml(String html) {
    // Visualforce agrega scripts al modo HTML. No forman parte del documento impreso.
    html = html.replaceAll('(?is)<script\\b[^>]*>.*?</script\\s*>', '');
    html = html.replaceAll('(?s)<!--.*?-->', '');
    String domain = URL.getOrgDomainUrl().toExternalForm();
    // Blob.toPDF utiliza el mismo motor de Visualforce; las imágenes requieren una URL absoluta.
    html = html.replace('src="/resource/', 'src="' + domain + '/resource/');
    html = html.replace('src=\'/resource/', 'src=\'' + domain + '/resource/');
    return html;
  }

  public static Fuente leerFuente(String jsonFuente) {
    if (String.isBlank(jsonFuente)) {
      throw new AuraHandledException(
        'Este archivo no contiene una copia editable. Genere los documentos con el nuevo proceso antes de editarlos.'
      );
    }
    Fuente fuente;
    try {
      fuente = (Fuente) JSON.deserialize(jsonFuente, Fuente.class);
    } catch (Exception error) {
      throw new AuraHandledException(
        'La copia editable del documento no es válida.'
      );
    }
    if (
      fuente == null ||
      String.isBlank(fuente.html) ||
      !new Set<String>{ PAGARE, CONTRATO, PIGNORACION }.contains(fuente.tipo)
    ) {
      throw new AuraHandledException(
        'La copia editable del documento no es válida.'
      );
    }
    return fuente;
  }

  public static String serializar(Fuente fuente) {
    String jsonFuente = JSON.serialize(fuente);
    if (jsonFuente.length() > MAX_SOURCE) {
      throw new AuraHandledException(
        'El texto del documento excede el tamaño permitido. Reduzca su extensión antes de guardar.'
      );
    }
    return jsonFuente;
  }

  /** Solo devuelve nodos de texto del body. CSS, atributos, imágenes y estructura quedan inaccesibles. */
  public static List<Bloque> bloques(String html) {
    List<Bloque> resultado = new List<Bloque>();
    Matcher tokens = Pattern.compile('(?s)<!--.*?-->|<[^>]+>|[^<]+')
      .matcher(html);
    Boolean enBody = false;
    Boolean ignorar = false;
    Integer parrafo = 0;
    String campoActual;
    Boolean campoConTexto = false;
    while (tokens.find()) {
      String token = tokens.group();
      if (token.startsWith('<')) {
        String lower = token.toLowerCase();
        if (lower.startsWith('<body'))
          enBody = true;
        if (lower.startsWith('</body'))
          enBody = false;
        if (lower.startsWith('<script') || lower.startsWith('<style'))
          ignorar = true;
        if (lower.startsWith('</script') || lower.startsWith('</style'))
          ignorar = false;
        if (enBody && lower.startsWith('<span')) {
          Matcher campo = Pattern.compile('data-legal-field="([a-zA-Z]+)"')
            .matcher(token);
          if (campo.find()) {
            campoActual = campo.group(1);
            campoConTexto = false;
          }
        }
        if (lower.startsWith('</span') && campoActual != null) {
          if (!campoConTexto) {
            Bloque vacio = new Bloque(
              't' + resultado.size(),
              '',
              parrafo,
              tokens.start(),
              tokens.start(),
              ''
            );
            vacio.campo = campoActual;
            resultado.add(vacio);
          }
          campoActual = null;
        }
        if (
          enBody &&
          Pattern.matches('(?s)<(?:p|div|td|th|h[1-6])(?:\\s[^>]*)?>', lower)
        )
          parrafo++;
        continue;
      }
      if (!enBody || ignorar)
        continue;
      String texto = token.unescapeHtml4().replaceAll('\\s+', ' ').trim();
      // Los marcadores invisibles de firma electrónica son parte del diseño técnico.
      if (String.isBlank(texto) || texto.startsWith('[[!'))
        continue;
      Bloque bloque = new Bloque(
        't' + resultado.size(),
        texto,
        parrafo,
        tokens.start(),
        tokens.end(),
        token
      );
      bloque.campo = campoActual;
      if (campoActual != null)
        campoConTexto = true;
      resultado.add(bloque);
    }
    return resultado;
  }

  @TestVisible
  private static String aplicarCambios(String html, String cambiosJson) {
    Map<String, Object> cambios;
    try {
      cambios = (Map<String, Object>) JSON.deserializeUntyped(cambiosJson);
    } catch (Exception error) {
      throw new AuraHandledException(
        'Los cambios enviados no tienen un formato válido.'
      );
    }
    if (cambios == null || cambios.isEmpty())
      throw new AuraHandledException('No se modificó ningún texto.');
    List<Bloque> textos = bloques(html);
    Set<String> claves = new Set<String>();
    for (Bloque bloque : textos)
      claves.add(bloque.clave);
    for (String clave : cambios.keySet()) {
      if (!claves.contains(clave) || !(cambios.get(clave) instanceof String)) {
        throw new AuraHandledException(
          'Solo puede modificar los bloques de texto del documento.'
        );
      }
      if (((String) cambios.get(clave)).length() > 20000)
        throw new AuraHandledException(
          'Un bloque de texto supera los 20.000 caracteres.'
        );
    }
    List<String> partes = new List<String>();
    Integer posicion = 0;
    for (Bloque bloque : textos) {
      if (!cambios.containsKey(bloque.clave))
        continue;
      partes.add(html.substring(posicion, bloque.inicio));
      String texto = (String) cambios.get(bloque.clave);
      // El texto se escapa: escribir HTML nunca modifica el diseño ni incorpora imágenes.
      Matcher inicio = Pattern.compile('^\\s*').matcher(bloque.original);
      Matcher fin = Pattern.compile('\\s*$').matcher(bloque.original);
      inicio.find();
      fin.find();
      partes.add(
        inicio.group() +
          texto.escapeHtml4().replace('\r\n', '\n').replace('\n', '<br/>') +
          fin.group()
      );
      posicion = bloque.fin;
    }
    partes.add(html.substring(posicion));
    return String.join(partes, '');
  }

  private static ResidentialLoanApplication solicitud(
    Id solicitudId,
    Boolean bloquear
  ) {
    return solicitud(solicitudId, bloquear, false);
  }

  private static ResidentialLoanApplication solicitud(
    Id solicitudId,
    Boolean bloquear,
    Boolean permitirOficialNoNotarial
  ) {
    if (solicitudId == null)
      throw new AuraHandledException('Solicitud requerida.');
    String consulta =
      'SELECT Id, Name, OwnerId, CreatedById, Status, RecordType.DeveloperName, FSC_Subestado__c, FSC_UsuarioPagaresYContratos__c, ' +
      'FSC_Pagares_y_Plantillas_Generados__c, FSC_Contrato_Generado__c, FSC_Pignoracion_Generada__c, ' +
      'FSC_RequiereContratoPagareNotarial__c, FSC_Excepcion_Contrato_Notarial__c, ' +
      'FSC_Requiere_Acto_Garantia__c, FSC_Acto_Garantia_Generado__c, ' +
      'FSC_PagareValidado__c, FSC_PagareValidadoOficial__c, FSC_ContratoValidado__c ' +
      'FROM ResidentialLoanApplication WHERE Id = :solicitudId';
    if (bloquear)
      consulta += ' FOR UPDATE';
    List<ResidentialLoanApplication> solicitudes = Database.query(consulta);
    if (solicitudes.isEmpty())
      throw new AuraHandledException('No tiene acceso a la solicitud.');
    ResidentialLoanApplication rla = solicitudes[0];
    Boolean esLegalOAdmin = FSC_RoleAuthorizationService.canManagePagares(
      rla.FSC_UsuarioPagaresYContratos__c
    );
    Boolean esOficialPermitido =
      permitirOficialNoNotarial &&
      !esPagareNotarial(rla) &&
      rla.OwnerId == UserInfo.getUserId();
    if (
      !(Test.isRunningTest() && bypassAuthorization) &&
      !esLegalOAdmin &&
      !esOficialPermitido
    ) {
      throw new AuraHandledException(
        'Solo el responsable de pagarés y contratos o un administrador puede realizar esta acción.'
      );
    }
    Boolean etapaValida =
      rla.FSC_Subestado__c == ETAPA ||
      (permitirOficialNoNotarial &&
      !esPagareNotarial(rla) &&
      (rla.FSC_Subestado__c == 'Generación de contrato' || rla.FSC_Subestado__c == 'Gestionar firmas'));
    Boolean requiereFlagGenerados = rla.FSC_Subestado__c == ETAPA;
    if (
      rla.Status != 'En proceso' ||
      !etapaValida ||
      (requiereFlagGenerados && !rla.FSC_Pagares_y_Plantillas_Generados__c)
    ) {
      throw new AuraHandledException(
        'La revisión solo está disponible después de generar los documentos y antes de validar.'
      );
    }
    return rla;
  }

  public static void asignarOficialPagareNoNotarialConsumo(
    List<ResidentialLoanApplication> nuevas,
    Map<Id, ResidentialLoanApplication> anteriores
  ) {
    if (nuevas == null || nuevas.isEmpty()) {
      return;
    }
    Id consumoRtId = Schema.SObjectType.ResidentialLoanApplication.getRecordTypeInfosByDeveloperName()
      .get('FSC_Solicitud_Credito_Consumo')
      ?.getRecordTypeId();
    if (consumoRtId == null) {
      return;
    }
    Set<Id> consumoIds = new Set<Id>();
    for (ResidentialLoanApplication rla : nuevas) {
      if (rla == null || rla.RecordTypeId != consumoRtId || rla.OwnerId == null) {
        continue;
      }
      Boolean enEtapaPendiente =
        rla.FSC_Subestado__c == ETAPA &&
        rla.FSC_Pagares_y_Plantillas_Generados__c != true &&
        rla.FSC_UsuarioPagaresYContratos__c != rla.OwnerId;
      if (enEtapaPendiente) {
        consumoIds.add(rla.Id);
      }
    }
    if (consumoIds.isEmpty()) {
      return;
    }
    Map<Id, Boolean> tieneSolaFirmaOCarta = new Map<Id, Boolean>();
    for (FSC_Garantia__c g : [
      SELECT FSC_Residential_Loan_Application__c, FSC_Clase_de_Garantia__c
      FROM FSC_Garantia__c
      WHERE FSC_Residential_Loan_Application__c IN :consumoIds
    ]) {
      String clase = g.FSC_Clase_de_Garantia__c == null ? '' : g.FSC_Clase_de_Garantia__c.trim().toUpperCase();
      if (clase == 'A SOLA FIRMA' || clase == 'CARTA DE COMPROMISO') {
        tieneSolaFirmaOCarta.put(g.FSC_Residential_Loan_Application__c, true);
      }
    }
    for (ResidentialLoanApplication rla : nuevas) {
      if (!consumoIds.contains(rla.Id)) {
        continue;
      }
      Boolean asignarOficial = tieneSolaFirmaOCarta.get(rla.Id) == true;
      if (!asignarOficial) {
        try {
          FSC_ConsumoDocumentoResolver.ResolucionDocumento res = FSC_ConsumoDocumentoResolver.resolve(
            rla.Id
          );
          if (
            res != null &&
            res.codigoPagare != FSC_ConsumoDocumentoResolver.PAGARE_NOTARIAL &&
            (res.codigoPagare == FSC_ConsumoDocumentoResolver.PAGARE_SIMPLE ||
            res.codigoPagare == FSC_ConsumoDocumentoResolver.PAGARE_SIMPLE_FIADOR)
          ) {
            asignarOficial = true;
          }
        } catch (Exception ignored) {
          // Si la garantía no está mapeada en el resolver, se respeta el resultado de FSC_Garantia__c.
        }
      }
      if (asignarOficial) {
        rla.FSC_UsuarioPagaresYContratos__c = rla.OwnerId;
      }
    }
  }

  public static Boolean esPagareNotarial(ResidentialLoanApplication rla) {
    if (rla == null)
      return true;
    String rt = rla.RecordType?.DeveloperName;
    if (rt == 'FSC_Solicitud_Credito_Consumo') {
      return FSC_ConsumoDocumentoResolver.resolve(rla.Id).codigoPagare ==
        FSC_ConsumoDocumentoResolver.PAGARE_NOTARIAL;
    }
    if (rt == 'FSC_Solicitud_Credito_PYME') {
      return rla.FSC_RequiereContratoPagareNotarial__c == true;
    }
    if (
      rt == 'FSC_Solicitud_Credito_Vehiculo' ||
      rt == 'FSC_Solicitud_Credito_Hipotecario'
    ) {
      return rla.FSC_Excepcion_Contrato_Notarial__c == true;
    }
    return true;
  }

  /** Replica las reglas actuales que deciden si se necesita un segundo documento. */
  public static String documentoAdicional(ResidentialLoanApplication rla) {
    String rt = rla.RecordType.DeveloperName;
    if (rt == 'FSC_Solicitud_Credito_Consumo') {
      FSC_ConsumoDocumentoResolver.ResolucionDocumento consumo = FSC_ConsumoDocumentoResolver.resolve(
        rla.Id
      );
      if (
        consumo.codigoPagare ==
        FSC_ConsumoDocumentoResolver.PAGARE_COMPLEMENTARIO &&
        consumo.tipoGarantia == FSC_ConsumoDocumentoResolver.GARANTIA_CD
      )
        return PIGNORACION;
      if (
        consumo.codigoPagare == FSC_ConsumoDocumentoResolver.PAGARE_SIMPLE ||
        consumo.codigoPagare ==
        FSC_ConsumoDocumentoResolver.PAGARE_SIMPLE_FIADOR
      )
        return null;
      if (
        consumo.codigoPagare == FSC_ConsumoDocumentoResolver.PAGARE_NOTARIAL &&
        rla.FSC_Excepcion_Contrato_Notarial__c != true
      )
        return null;
    }
    if (
      rt == 'FSC_Solicitud_Credito_PYME' &&
      rla.FSC_RequiereContratoPagareNotarial__c == true &&
      rla.FSC_Excepcion_Contrato_Notarial__c != true
    )
      return null;
    return FSC_RLAContractTemplateResolver.resolve(rla.Id).aplicaContrato
      ? CONTRATO
      : null;
  }

  private static Map<String, ContentVersion> archivos(Id solicitudId) {
    Map<String, ContentVersion> resultado = new Map<String, ContentVersion>();
    Set<Id> ids = new Set<Id>();
    for (ContentDocumentLink enlace : [
      SELECT ContentDocumentId
      FROM ContentDocumentLink
      WHERE LinkedEntityId = :solicitudId
    ])
      ids.add(enlace.ContentDocumentId);
    if (ids.isEmpty())
      return resultado;
    for (ContentVersion version : [
      SELECT
        Id,
        ContentDocumentId,
        Title,
        PathOnClient,
        FSC_ContenidoLegal__c,
        FSC_EnviarDocumento__c,
        FSC_FechaEnvioFirma__c,
        FSC_Firmado__c,
        Description,
        SharingPrivacy,
        SharingOption
      FROM ContentVersion
      WHERE ContentDocumentId IN :ids AND IsLatest = TRUE
      ORDER BY CreatedDate DESC
    ]) {
      String tipo;
      if (!String.isBlank(version.FSC_ContenidoLegal__c)) {
        tipo = leerFuente(version.FSC_ContenidoLegal__c).tipo;
      } else {
        String titulo = version.Title.toLowerCase().replace('é', 'e');
        if (titulo.startsWith('pagare '))
          tipo = PAGARE;
        else if (titulo.startsWith('contrato '))
          tipo = CONTRATO;
        else if (titulo.startsWith('modelo de pignoracion'))
          tipo = PIGNORACION;
      }
      if (tipo != null && !resultado.containsKey(tipo))
        resultado.put(tipo, version);
    }
    return resultado;
  }

  public static Id obtenerPagareIdEnFirmas(Id solicitudId) {
    if (solicitudId == null) {
      return null;
    }
    Map<String, ContentVersion> documentos = archivos(solicitudId);
    return documentos.get(PAGARE)?.Id;
  }

  public static Map<String, Object> contexto(Id solicitudId) {
    ResidentialLoanApplication rla = solicitud(solicitudId, false, true);
    Map<String, ContentVersion> documentos = archivos(solicitudId);
    String adicional = documentoAdicional(rla);
    Boolean listo =
      documentos.containsKey(PAGARE) &&
      (adicional == null || documentos.containsKey(adicional)) &&
      (rla.FSC_Requiere_Acto_Garantia__c != true ||
      rla.FSC_Acto_Garantia_Generado__c == true);
    Boolean notarial = esPagareNotarial(rla);
    Boolean esLegalOAdmin =
      (Test.isRunningTest() && bypassAuthorization) ||
      FSC_RoleAuthorizationService.canManagePagares(
        rla.FSC_UsuarioPagaresYContratos__c
      );
    Boolean esOficial = rla.OwnerId == UserInfo.getUserId();
    Boolean pagareYaValidado = rla.FSC_PagareValidado__c == true || rla.FSC_PagareValidadoOficial__c == true;
    Boolean puedeEditarPagare = !pagareYaValidado && (notarial
      ? esLegalOAdmin
      : (esOficial || esLegalOAdmin));
    Boolean esAdmin = FSC_RoleAuthorizationService.isAdmin();
    Boolean puedeValidarPagare = !pagareYaValidado && (notarial
      ? esLegalOAdmin
      : (esOficial || esAdmin || (Test.isRunningTest() && bypassAuthorization)));
    Boolean puedeEditarContrato = adicional != null && esLegalOAdmin;
    Boolean puedeValidarContrato = adicional != null && esLegalOAdmin;
    return new Map<String, Object>{
      'pagareId' => documentos.get(PAGARE)?.Id,
      'contratoId' => documentos.get(
          adicional == PIGNORACION ? PIGNORACION : CONTRATO
        )
        ?.Id,
      'listo' => listo,
      'requiereAdicional' => adicional != null,
      'esPagareNotarial' => notarial,
      'pagareValidado' => pagareYaValidado,
      'contratoValidado' => rla.FSC_ContratoValidado__c == true,
      'puedeEditarPagare' => puedeEditarPagare,
      'puedeValidarPagare' => puedeValidarPagare,
      'puedeEditarContrato' => puedeEditarContrato,
      'puedeValidarContrato' => puedeValidarContrato,
      'mensajePendiente' => listo
        ? ''
        : 'Espere la generación de todos los documentos requeridos. Puede actualizar su disponibilidad o reintentar la generación.'
    };
  }

  private static ContentVersion versionEditable(Id solicitudId, Id versionId) {
    if (versionId == null)
      throw new AuraHandledException('Documento requerido.');
    for (ContentVersion version : archivos(solicitudId).values()) {
      if (version.Id == versionId) {
        if (
          version.FSC_FechaEnvioFirma__c != null ||
          version.FSC_Firmado__c == true
        ) {
          throw new AuraHandledException(
            'No se puede editar un documento enviado a firma o firmado.'
          );
        }
        return version;
      }
    }
    throw new AuraHandledException(
      'El documento cambió o no pertenece a esta solicitud. Cierre y vuelva a abrir el editor.'
    );
  }

  public static Map<String, Object> obtenerDocumento(
    Id solicitudId,
    Id versionId
  ) {
    ResidentialLoanApplication rla = solicitud(solicitudId, false, true);
    ContentVersion version = versionEditable(solicitudId, versionId);
    Fuente fuente = leerFuente(version.FSC_ContenidoLegal__c);
    if (
      fuente.tipo == PAGARE &&
      (rla.FSC_PagareValidado__c == true || rla.FSC_PagareValidadoOficial__c == true)
    ) {
      throw new AuraHandledException(
        'El pagaré ya fue validado y no puede modificarse.'
      );
    }
    if (
      !(Test.isRunningTest() && bypassAuthorization) &&
      !FSC_RoleAuthorizationService.canManagePagares(
        rla.FSC_UsuarioPagaresYContratos__c
      ) &&
      fuente.tipo != PAGARE
    ) {
      throw new AuraHandledException(
        'Solo el área Legal puede editar este documento.'
      );
    }
    return new Map<String, Object>{
      'titulo' => version.Title,
      'bloques' => bloques(fuente.html)
    };
  }

  public static Id guardar(Id solicitudId, Id versionId, String cambiosJson) {
    ResidentialLoanApplication rla = solicitud(solicitudId, false, true);
    ContentVersion anterior = versionEditable(solicitudId, versionId);
    Fuente fuente = leerFuente(anterior.FSC_ContenidoLegal__c);
    if (
      fuente.tipo == PAGARE &&
      (rla.FSC_PagareValidado__c == true || rla.FSC_PagareValidadoOficial__c == true)
    ) {
      throw new AuraHandledException(
        'El pagaré ya fue validado y no puede modificarse.'
      );
    }
    if (
      !(Test.isRunningTest() && bypassAuthorization) &&
      !FSC_RoleAuthorizationService.canManagePagares(
        rla.FSC_UsuarioPagaresYContratos__c
      ) &&
      fuente.tipo != PAGARE
    ) {
      throw new AuraHandledException(
        'Solo el área Legal puede editar este documento.'
      );
    }
    Map<String, Object> cambios;
    try {
      cambios = (Map<String, Object>) JSON.deserializeUntyped(cambiosJson);
    } catch (Exception error) {
      throw new AuraHandledException(
        'Los cambios enviados no tienen un formato válido.'
      );
    }
    if (fuente.camposManuales == null)
      fuente.camposManuales = new Set<String>();
    for (Bloque bloque : bloques(fuente.html)) {
      if (
        bloque.campo != null &&
        cambios != null &&
        cambios.containsKey(bloque.clave)
      )
        fuente.camposManuales.add(bloque.campo);
    }
    fuente.html = aplicarCambios(fuente.html, cambiosJson);
    String fuenteJson = serializar(fuente);
    // Renderizar antes del DML permite mantener intacto el anterior ante cualquier error.
    Blob pdf = Test.isRunningTest()
      ? Blob.valueOf('PDF EDITADO')
      : Blob.toPDF(fuente.html);
    if (pdf == null || pdf.size() == 0)
      throw new AuraHandledException('No fue posible generar el PDF editado.');
    solicitud(solicitudId, true, true);
    versionEditable(solicitudId, versionId);
    Blob docx = FSC_DocumentoLegalWordBuilder.generarDocx(
      fuente.html,
      anterior.Title
    );
    Id nuevaVersionId = new ArchivosAutorizados()
      .reemplazar(anterior, fuenteJson, pdf);
    enviarCopiaWordAreaLegal(solicitudId, anterior.Title, fuente.tipo, docx);
    return nuevaVersionId;
  }

  @TestVisible
  private static List<String> resolverDestinatariosEmailLegal(
    String emailAsignadoLegal,
    String emailUsuarioEjecutor
  ) {
    List<String> destinatarios = new List<String>();
    Set<String> normalizados = new Set<String>();
    for (
      String candidato : new List<String>{
        emailAsignadoLegal,
        emailUsuarioEjecutor
      }
    ) {
      if (String.isBlank(candidato)) {
        continue;
      }
      String limpio = candidato.trim();
      String clave = limpio.toLowerCase();
      if (!normalizados.contains(clave)) {
        normalizados.add(clave);
        destinatarios.add(limpio);
      }
    }
    return destinatarios;
  }

  private static String etiquetaTipoDocumento(String tipo) {
    if (tipo == PAGARE)
      return 'Pagaré';
    if (tipo == PIGNORACION)
      return 'Pignoración';
    return 'Contrato';
  }

  public static void despacharCopiaWordLegal(
    Id solicitudId,
    String tituloDocumento,
    String tipoDocumento,
    Blob docx
  ) {
    enviarCopiaWordAreaLegal(solicitudId, tituloDocumento, tipoDocumento, docx, true);
  }

  public static void despacharCopiaWordLegal(
    Id solicitudId,
    String tituloDocumento,
    String tipoDocumento,
    Blob docx,
    Boolean esEdicion
  ) {
    enviarCopiaWordAreaLegal(
      solicitudId,
      tituloDocumento,
      tipoDocumento,
      docx,
      esEdicion == true
    );
  }

  private static void enviarCopiaWordAreaLegal(
    Id solicitudId,
    String tituloDocumento,
    String tipoDocumento,
    Blob docx
  ) {
    enviarCopiaWordAreaLegal(
      solicitudId,
      tituloDocumento,
      tipoDocumento,
      docx,
      true
    );
  }

  private static void enviarCopiaWordAreaLegal(
    Id solicitudId,
    String tituloDocumento,
    String tipoDocumento,
    Blob docx,
    Boolean esEdicion
  ) {
    ultimoDocxGenerado = docx;
    ultimoNombreArchivoWord = FSC_DocumentoLegalWordBuilder.nombreArchivoDocx(
      tituloDocumento
    );
    ultimosDestinatariosWord = new List<String>();
    if (docx == null || docx.size() == 0) {
      return;
    }

    ResidentialLoanApplication infoSolicitud = new ArchivosAutorizados()
      .consultarDatosEnvioLegal(solicitudId);
    String emailAsignado = infoSolicitud?.FSC_UsuarioPagaresYContratos__r?.Email;
    List<String> destinatarios = resolverDestinatariosEmailLegal(
      emailAsignado,
      UserInfo.getUserEmail()
    );
    ultimosDestinatariosWord = new List<String>(destinatarios);
    if (destinatarios.isEmpty()) {
      return;
    }

    String etiquetaTipo = etiquetaTipoDocumento(tipoDocumento);
    String nombreSolicitud = infoSolicitud != null &&
      !String.isBlank(infoSolicitud.Name)
      ? infoSolicitud.Name
      : String.valueOf(solicitudId);
    String nombreCliente = infoSolicitud?.Account?.Name != null
      ? infoSolicitud.Account.Name
      : 'N/D';
    String responsableLegal = infoSolicitud?.FSC_UsuarioPagaresYContratos__r?.Name !=
      null
      ? infoSolicitud.FSC_UsuarioPagaresYContratos__r.Name
      : UserInfo.getName();
    String enlaceSolicitud =
      URL.getOrgDomainUrl().toExternalForm() +
      '/lightning/r/ResidentialLoanApplication/' +
      solicitudId +
      '/view';

    Messaging.EmailFileAttachment adjuntoWord = new Messaging.EmailFileAttachment();
    adjuntoWord.setFileName(ultimoNombreArchivoWord);
    adjuntoWord.setContentType(
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
    );
    adjuntoWord.setBody(docx);

    String prefijoAsunto = esEdicion
      ? '[Confidencial Área Legal] Copia Word editada - '
      : '[Confidencial Área Legal] Copia Word editable - ';
    String parrafoIntro = esEdicion
      ? '<p>Se adjunta la copia editable en formato Microsoft Word (<code>.docx</code>) generada tras guardar cambios en el documento legal:</p>'
      : '<p>Se adjunta la copia editable en formato Microsoft Word (<code>.docx</code>) generada automáticamente en la emisión inicial del documento legal para revisión del Área Legal:</p>';
    ultimoAsuntoWord = prefijoAsunto + etiquetaTipo + ' - ' + nombreSolicitud;

    Messaging.SingleEmailMessage correo = new Messaging.SingleEmailMessage();
    correo.setToAddresses(destinatarios);
    correo.setSaveAsActivity(false);
    correo.setSubject(ultimoAsuntoWord);
    correo.setHtmlBody(
      '<div style="font-family:Arial,sans-serif;font-size:12pt;color:#333333;line-height:1.45;">' +
        '<p>Estimado equipo de <strong>Área Legal</strong>,</p>' +
        parrafoIntro +
        '<ul>' +
        '<li><strong>Solicitud de crédito:</strong> <a href="' +
        enlaceSolicitud.escapeHtml4() +
        '">' +
        nombreSolicitud.escapeHtml4() +
        '</a></li>' +
        '<li><strong>Cliente:</strong> ' +
        nombreCliente.escapeHtml4() +
        '</li>' +
        '<li><strong>Tipo de documento:</strong> ' +
        etiquetaTipo.escapeHtml4() +
        '</li>' +
        '<li><strong>Documento:</strong> ' +
        (String.isBlank(tituloDocumento) ? etiquetaTipo : tituloDocumento)
          .escapeHtml4() +
        '</li>' +
        '<li><strong>Responsable Legal asignado:</strong> ' +
        responsableLegal.escapeHtml4() +
        '</li>' +
        '<li><strong>Editado por:</strong> ' +
        UserInfo.getName().escapeHtml4() +
        '</li>' +
        '</ul>' +
        '<p style="font-size:10pt;color:#666666;border-left:3px solid #003366;padding-left:10px;">' +
        '<strong>Nota de confidencialidad:</strong> Este archivo editable Word es de uso exclusivo del Área Legal y no se almacena ni expone en Salesforce, donde únicamente permanece la versión oficial en PDF.' +
        '</p>' +
        '</div>'
    );
    correo.setFileAttachments(
      new List<Messaging.EmailFileAttachment>{ adjuntoWord }
    );

    try {
      Messaging.sendEmail(
        new List<Messaging.SingleEmailMessage>{ correo },
        false
      );
    } catch (System.EmailException emailError) {
      System.debug(
        LoggingLevel.WARN,
        'No fue posible despachar el correo con copia Word al Área Legal: ' +
        emailError.getMessage()
      );
    }
  }

  // La autorización y el acceso a la solicitud se verifican antes de entrar aquí.
  // Permite reemplazar archivos creados por otro responsable después de una reasignación.
  private without sharing class ArchivosAutorizados {
    public ResidentialLoanApplication consultarDatosEnvioLegal(Id solicitudId) {
      List<ResidentialLoanApplication> registros = [
        SELECT
          Id,
          Name,
          Account.Name,
          FSC_UsuarioPagaresYContratos__c,
          FSC_UsuarioPagaresYContratos__r.Name,
          FSC_UsuarioPagaresYContratos__r.Email
        FROM ResidentialLoanApplication
        WHERE Id = :solicitudId
        LIMIT 1
      ];
      return registros.isEmpty() ? null : registros[0];
    }

    public void actualizarSolicitud(ResidentialLoanApplication rla) {
      update rla;
    }

    public Id reemplazar(ContentVersion anterior, String fuenteJson, Blob pdf) {
      List<ContentDocumentLink> enlaces = [
        SELECT LinkedEntityId, ShareType, Visibility
        FROM ContentDocumentLink
        WHERE ContentDocumentId = :anterior.ContentDocumentId
      ];
      Savepoint punto = Database.setSavepoint();
      try {
        ContentVersion nueva = new ContentVersion(
          Title = anterior.Title,
          PathOnClient = anterior.PathOnClient,
          VersionData = pdf,
          FSC_ContenidoLegal__c = fuenteJson,
          FSC_EnviarDocumento__c = anterior.FSC_EnviarDocumento__c,
          Description = anterior.Description,
          SharingPrivacy = anterior.SharingPrivacy,
          SharingOption = anterior.SharingOption
        );
        insert nueva;
        nueva = [
          SELECT Id, ContentDocumentId
          FROM ContentVersion
          WHERE Id = :nueva.Id
        ];
        List<ContentDocumentLink> nuevosEnlaces = new List<ContentDocumentLink>();
        for (ContentDocumentLink enlace : enlaces) {
          if (enlace.LinkedEntityId == UserInfo.getUserId())
            continue;
          nuevosEnlaces.add(
            new ContentDocumentLink(
              ContentDocumentId = nueva.ContentDocumentId,
              LinkedEntityId = enlace.LinkedEntityId,
              ShareType = enlace.ShareType == 'I' ? 'V' : enlace.ShareType,
              Visibility = enlace.Visibility
            )
          );
        }
        insert nuevosEnlaces;
        delete new ContentDocument(Id = anterior.ContentDocumentId);
        return nueva.Id;
      } catch (Exception error) {
        Database.rollback(punto);
        throw new AuraHandledException(
          'No se pudo reemplazar el documento. El archivo anterior se conserva. ' +
          error.getMessage()
        );
      }
    }
  }

  public static void validar(Id solicitudId) {
    ResidentialLoanApplication rla = solicitud(solicitudId, true);
    if (contexto(solicitudId).get('listo') != true)
      throw new AuraHandledException(
        'Debe esperar a que se generen todos los documentos requeridos antes de validar.'
      );
    Boolean notarial = esPagareNotarial(rla);
    Boolean pagareYaValidadoPorOficial =
      rla.FSC_PagareValidado__c == true || rla.FSC_PagareValidadoOficial__c == true;
    if (!notarial && !pagareYaValidadoPorOficial) {
      // SOL-0536: Legal valida el Contrato/Pignoración y deriva a Generación de contrato (Etapa 5) para que el Oficial valide su Pagaré No Notarial.
      update new ResidentialLoanApplication(
        Id = solicitudId,
        FSC_ContratoValidado__c = true,
        FSC_Subestado__c = 'Generación de contrato'
      );
      notificarOficialPagareNoNotarialSinResetContrato(solicitudId);
      return;
    }
    update new ResidentialLoanApplication(
      Id = solicitudId,
      FSC_PagareValidado__c = true,
      FSC_ContratoValidado__c = true,
      FSC_Subestado__c = 'Gestionar firmas'
    );
  }

  public static Map<String, Object> validarPagare(Id solicitudId) {
    ResidentialLoanApplication rla = solicitud(solicitudId, true, true);
    if (contexto(solicitudId).get('listo') != true) {
      throw new AuraHandledException(
        'Debe esperar a que se generen todos los documentos requeridos antes de validar.'
      );
    }
    Boolean requiereContrato = documentoAdicional(rla) != null;
    Boolean avanzar = !requiereContrato || rla.FSC_ContratoValidado__c == true;
    ResidentialLoanApplication upd = new ResidentialLoanApplication(
      Id = solicitudId,
      FSC_PagareValidado__c = true,
      FSC_PagareValidadoOficial__c = !esPagareNotarial(rla)
    );
    if (avanzar) {
      upd.FSC_Subestado__c = 'Gestionar firmas';
    }
    new ArchivosAutorizados().actualizarSolicitud(upd);
    return new Map<String, Object>{
      'avanzar' => avanzar,
      'pagareValidado' => true,
      'contratoValidado' => rla.FSC_ContratoValidado__c == true
    };
  }

  public static Map<String, Object> validarContrato(Id solicitudId) {
    ResidentialLoanApplication rla = solicitud(solicitudId, true, false);
    if (contexto(solicitudId).get('listo') != true) {
      throw new AuraHandledException(
        'Debe esperar a que se generen todos los documentos requeridos antes de validar.'
      );
    }
    Boolean pagareValidado = rla.FSC_PagareValidado__c == true || rla.FSC_PagareValidadoOficial__c == true;
    ResidentialLoanApplication upd = new ResidentialLoanApplication(
      Id = solicitudId,
      FSC_ContratoValidado__c = true
    );
    if (pagareValidado) {
      upd.FSC_Subestado__c = 'Gestionar firmas';
    } else if (!esPagareNotarial(rla)) {
      upd.FSC_Subestado__c = 'Generación de contrato';
    }
    new ArchivosAutorizados().actualizarSolicitud(upd);
    if (!pagareValidado && !esPagareNotarial(rla)) {
      notificarOficialPagareNoNotarialSinResetContrato(solicitudId);
    }
    return new Map<String, Object>{
      'avanzar' => pagareValidado,
      'pagareValidado' => pagareValidado,
      'contratoValidado' => true
    };
  }

  private static void notificarOficialPagareNoNotarialSinResetContrato(Id solicitudId) {
    if (solicitudId == null) {
      return;
    }
    List<ResidentialLoanApplication> rlas = [
      SELECT Id, Name, OwnerId
      FROM ResidentialLoanApplication
      WHERE Id = :solicitudId
      LIMIT 1
    ];
    if (rlas.isEmpty() || rlas[0].OwnerId == null) {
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
        notif.setTitle('Validación de pagaré no notarial pendiente');
        notif.setBody(
          'El contrato de la solicitud ' +
            rlas[0].Name +
            ' fue validado por Legal. Revise y valide el pagaré no notarial para continuar a firmas.'
        );
        notif.setNotificationTypeId(tipos[0].Id);
        notif.setTargetId(rlas[0].Id);
        notif.send(new Set<String>{ String.valueOf(rlas[0].OwnerId) });
      }
    } catch (Exception ignored) {
    }
  }

  private static final Set<String> CLASES_GARANTIA_SALTO_FIRMAS = new Set<String>{
    'A SOLA FIRMA',
    'CARTA COMPROMISO EMPRESARIAL',
    'CARTA DE COMPROMISO',
    'CARTA DE DESCUENTO NOMINA',
    'PAGARE SIMPLE'
  };

  public static Boolean esConsumoSaltoDirectoFirmas(Id solicitudId) {
    if (solicitudId == null) {
      return false;
    }
    return filtrarConsumoSaltoDirectoFirmas(new Set<Id>{ solicitudId }).contains(solicitudId);
  }

  /**
   * Retorna los IDs de solicitudes de Crédito Consumo que tienen al menos una garantía
   * elegible para salto directo a 'Gestionar firmas' y no requieren pagaré notarial.
   */
  public static Set<Id> filtrarConsumoSaltoDirectoFirmas(Set<Id> solicitudIds) {
    Set<Id> elegibles = new Set<Id>();
    if (solicitudIds == null || solicitudIds.isEmpty()) {
      return elegibles;
    }
    Set<Id> consumoIds = new Set<Id>();
    for (ResidentialLoanApplication rla : [
      SELECT Id, RecordType.DeveloperName, FSC_RequiereContratoPagareNotarial__c, FSC_Monto__c
      FROM ResidentialLoanApplication
      WHERE Id IN :solicitudIds
    ]) {
      if (
        rla.RecordType?.DeveloperName == 'FSC_Solicitud_Credito_Consumo' &&
        rla.FSC_RequiereContratoPagareNotarial__c != true &&
        (rla.FSC_Monto__c == null || rla.FSC_Monto__c <= 2000000)
      ) {
        consumoIds.add(rla.Id);
      }
    }
    if (consumoIds.isEmpty()) {
      return elegibles;
    }
    for (FSC_Garantia__c g : [
      SELECT FSC_Residential_Loan_Application__c, FSC_Clase_de_Garantia__c
      FROM FSC_Garantia__c
      WHERE FSC_Residential_Loan_Application__c IN :consumoIds
    ]) {
      if (CLASES_GARANTIA_SALTO_FIRMAS.contains(normalizarClaseGarantia(g.FSC_Clase_de_Garantia__c))) {
        elegibles.add(g.FSC_Residential_Loan_Application__c);
      }
    }
    return elegibles;
  }

  private static String normalizarClaseGarantia(String valor) {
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

  public static void notificarOficialPagareNoNotarial(Id solicitudId) {
    if (solicitudId == null) {
      return;
    }
    List<ResidentialLoanApplication> rlas = [
      SELECT
        Id,
        Name,
        OwnerId,
        Owner.Email,
        Owner.Name,
        RecordType.DeveloperName,
        FSC_RequiereContratoPagareNotarial__c,
        FSC_Excepcion_Contrato_Notarial__c
      FROM ResidentialLoanApplication
      WHERE Id = :solicitudId
      LIMIT 1
    ];
    if (rlas.isEmpty()) {
      return;
    }
    ResidentialLoanApplication rla = rlas[0];
    new ArchivosAutorizados()
      .actualizarSolicitud(
        new ResidentialLoanApplication(
          Id = solicitudId,
          FSC_PagareValidado__c = false,
          FSC_ContratoValidado__c = false
        )
      );
    if (esPagareNotarial(rla) || rla.OwnerId == null) {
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
        notif.setTitle('Validación de pagaré pendiente');
        notif.setBody(
          'Se generó el pagaré de la solicitud ' +
            rla.Name +
            '. Ingrese al crédito para revisarlo, editarlo si aplica y validarlo.'
        );
        notif.setNotificationTypeId(tipos[0].Id);
        notif.setTargetId(rla.Id);
        notif.send(new Set<String>{ String.valueOf(rla.OwnerId) });
      }
    } catch (Exception e) {
      System.debug(LoggingLevel.WARN, 'CustomNotification error: ' + e.getMessage());
    }
    if (!String.isBlank(rla.Owner?.Email)) {
      try {
        String enlace =
          URL.getOrgDomainUrl().toExternalForm() +
          '/lightning/r/ResidentialLoanApplication/' +
          rla.Id +
          '/view';
        Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
        mail.setToAddresses(new List<String>{ rla.Owner.Email });
        mail.setSaveAsActivity(false);
        mail.setSubject('Validación de pagaré pendiente - ' + rla.Name);
        mail.setHtmlBody(
          '<p>Estimado/a <strong>' +
            (rla.Owner.Name != null ? rla.Owner.Name.escapeHtml4() : '') +
            '</strong>,</p>' +
            '<p>Se ha generado el pagaré (no notarial) para la solicitud <a href="' +
            enlace.escapeHtml4() +
            '">' +
            rla.Name.escapeHtml4() +
            '</a>.</p>' +
            '<p>Por favor ingrese al crédito para revisar el pagaré, editarlo si es necesario y presionar <strong>Validar pagaré</strong>.</p>'
        );
        Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ mail }, false);
      } catch (Exception e) {
        System.debug(LoggingLevel.WARN, 'Email error: ' + e.getMessage());
      }
    }
  }

  public static void reintentar(Id solicitudId) {
    solicitud(solicitudId, true, true);
    System.enqueueJob(
      new FSC_GenerarContratoPDFQueueable(new List<Id>{ solicitudId }, true)
    );
  }

  /** SOL-0536: ABANKS y Post-Desembolso completan número de préstamo y fechas de apertura/vencimiento sin sobrescribir cláusulas editadas. */
  public static String completarComplementario(
    String fuenteJson,
    ResidentialLoanApplication rla
  ) {
    Fuente fuente = leerFuente(fuenteJson);
    if (!String.isBlank(rla.FSC_NumeroPrestamoAbanks__c)) {
      actualizarCampo(
        fuente,
        'numeroPrestamo',
        rla.FSC_NumeroPrestamoAbanks__c.trim()
      );
    }
    Boolean estaDesembolsado =
      rla.getPopulatedFieldsAsMap().get('FSC_FechaDesembolsoEfectivo__c') != null ||
      rla.getPopulatedFieldsAsMap().get('FSC_Desembolso_Realizado__c') == true ||
      rla.getPopulatedFieldsAsMap().get('FSC_DesembolsoAPIExitoso__c') == true;
    if (estaDesembolsado) {
      Date inicio = rla.FSC_FechaDesembolsoEfectivo__c != null
        ? rla.FSC_FechaDesembolsoEfectivo__c
        : (rla.FSC_Fecha_Contrato__c == null ? Date.today() : rla.FSC_Fecha_Contrato__c);
      Date fechaVenc = rla.FSC_FechaVencimiento__c;
      if (fechaVenc == null) {
        fechaVenc = inicio.addMonths(
          rla.FSC_PlazoMesesAprobado__c == null
            ? 0
            : Integer.valueOf(rla.FSC_PlazoMesesAprobado__c)
        );
      }
      String aperturaTexto = FSC_ContratoFormatoService.fechaCortaEnLetras(inicio);
      String vencTexto = FSC_ContratoFormatoService.fechaCortaEnLetras(fechaVenc);
      actualizarCampo(fuente, 'fechaApertura', aperturaTexto);
      actualizarCampo(fuente, 'fechaAperturaContrato', aperturaTexto);
      actualizarCampo(fuente, 'fechaVencimiento', vencTexto);
      actualizarCampo(
        fuente,
        'fechaNotarial',
        FSC_PagareComercialComplementarioCtrl.formatFechaNotarialPostDesembolso(inicio)
      );
    }
    return serializar(fuente);
  }

  private static void actualizarCampo(
    Fuente fuente,
    String campo,
    String valor
  ) {
    if (fuente.camposManuales != null && fuente.camposManuales.contains(campo))
      return;
    Matcher contenido = Pattern.compile(
        '(?s)<span\\b[^>]*data-legal-field="' + campo + '"[^>]*>(.*?)</span>'
      )
      .matcher(fuente.html);
    if (contenido.find())
      fuente.html =
        fuente.html.substring(0, contenido.start(1)) +
        valor.escapeHtml4() +
        fuente.html.substring(contenido.end(1));
  }
}