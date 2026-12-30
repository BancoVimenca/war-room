/**
 * Name: LeadConvertService
 * Description:
 *  Servicio Apex para convertir Leads SIN usar el wizard estándar.
 *  - Ejecuta Database.convertLead()
 *  - Si falla por Validation Rules (u otras reglas), devuelve el mensaje NATIVO
 *    para que el LWC lo muestre en pantalla.
 *  - Usa Savepoint/Rollback para no dejar Account pre-creada si la conversión falla.
 *
 *  No crea Opportunity.
 *
 * Last modified: 2026-01-19
 * Autor: Jhonny Peroza
 */
@SuppressWarnings('PMD')
public with sharing class LeadConvertService {
  @TestVisible public static Boolean simulateNonAdminUser = false;

  // Segmentos válidos para Personas Jurídicas según metadata del RecordType
  public static final Set<String> VALID_PJ_SEGMENTS = new Set<String>{
    '8', '9', '10', '11', '12', '13', '14', '15', '99'
  };
  public static final String DEFAULT_PJ_SEGMENT = '99';

  // Segmentos válidos para Personas Físicas según metadata del RecordType
  public static final Set<String> VALID_PF_SEGMENTS = new Set<String>{
    '1', '3', '4', '6', '7', '99'
  };
  public static final String DEFAULT_PF_SEGMENT = '99';

  public class ConvertResponse {
    @AuraEnabled
    public Boolean success;
    @AuraEnabled
    public String message;

    @AuraEnabled
    public Id leadId;
    @AuraEnabled
    public Id accountId;
    @AuraEnabled
    public Id contactId;
    @AuraEnabled
    public Id opportunityId;

    @AuraEnabled
    public String errorType;
    @AuraEnabled
    public String errorDetail;
    @AuraEnabled
    public List<String> validationErrors;
  }

  @AuraEnabled
  public static ConvertResponse convertOne(Id leadId) {
    System.debug('on LeadConvertService.convertOne(leadId=' + leadId + ')');

    ConvertResponse resp = new ConvertResponse();
    resp.leadId = leadId;

    Savepoint sp;

    if (leadId == null) {
      resp.success = false;
      resp.message = 'leadId es requerido.';
      return resp;
    }

    Lead l = [
      SELECT Id, OwnerId, IsConverted, RecordType.DeveloperName, FirstName, LastName, Company,
             LEA_TipoIdentificacion__c, LEA_NumIdentificacion__c, LEA_RNC__c, LEA_CIF__c, LEA_Segmento__c,
             LEA_Tipo_Persona_PF__c, LEA_Tipo_Cliente_PF__c, ACC_Tipo_Persona_PJ__c,
             LEA_Tipo_Vinculacion__c, LEA_Tipo_Actividad__c, LEA_Actividad_Economica__c, LEA_Tipo_Sector__c,
             LEA_Nombre_Corto_Comercial__c, LEA_Tipo_Organizacion__c, LEA_Fecha_Fundacion__c,
             LEA_Fecha_Cierre_Fiscal__c, LEA_Nacionalidad__c, LEA_Clasificacion_Empresa__c, LEA_Tipo_Cliente_PJ__c,
             LEA_PersonBirthdate__c, LEA_Tipo_de_vivienda__c, LEA_Estado_Civil__c,
             LEA_Empleo_Actual_Anterior__c, LEA_Empresa__c, LEA_Puesto_de_trabajo__c, LEA_Ocupacion__c,
             LEA_Tipo_de_empleado__c, LEA_Tiempo_de_empresa__c, LEA_Fecha_de_ingreso__c,
             LEA_Salario__c, LEA_Direcci_n_de_la_empresa__c,
             LEA_Fuente_de_ingresos__c, LEA_Periodo__c, LEA_Ingresos__c, LEA_Fecha_Informacion__c,
             LEA_Total_Activos__c, LEA_Moneda__c, LEA_Ventas_Ingresos_Anuales__c, LEA_Patrimonio_Num__c,
             LEA_Tipo_Referencia1__c, LEA_Nombre_Referencia1__c, LEA_Telefono_Referencia1__c, LEA_Direccion_Referencia1__c,
             LEA_Tipo_Referencia2__c, LEA_Nombre_Referencia2__c, LEA_Telefono_Referencia2__c, LEA_Direccion_Referencia2__c,
             LEA_Calle__c, LEA_Numero__c, LEA_Pais__c, LEA_Provincia__c, LEA_Municipio__c,
             LEA_EsEmpleado_Vimenca__c, LEA_EsEmpleado_GrupoVimenca__c, LEA_EsProveedor__c, LEA_EmpresaGrupo__c,
             LEA_Posee_Otra_Nacionalidad__c, LEA_Otra_Nacionalidad__c, LEA_Posee_Resid_Otro_Pais__c, LEA_Pais_Residencia_Legal__c,
             LEA_Persona_PEP__c, LEA_Resultado_Validacion__c, LEA_Calificacion_de_cliente__c, LEA_Vinculacion_Prevencion__c,
             LEA_Principal1__c, LEA_Via_de_Contacto1__c, LEA_Numero_Correo1__c, LEA_Telefonica1__c,
             LEA_Principal2__c, LEA_Via_de_Contacto2__c, LEA_Numero_Correo2__c,
             LEA_Principal3__c, LEA_Via_de_Contacto3__c, LEA_Numero_Correo3__c,
             LEA_Apellido_FATCA__c, LEA_Ciudad_FATCA__c, LEA_Codigo_Postal_FATCA__c, LEA_Direccion_FATCA__c,
             LEA_Estado_FATCA__c, LEA_Fecha_Expiracion_FATCA__c, LEA_Nombre_FATCA__c, LEA_N_Pasaporte_FATCA__c,
             LEA_SSN_FATCA__c, LEA_TIN_FATCA__c, LEA_Telefono_FATCA__c, LEA_Nacionalidad_FATCA__c,
             LEA_Direccion_Trabajo_PEP__c, LEA_Fecha_Decreto_PEP__c, LEA_Institucion_Trabajo_PEP__c, LEA_Nacionalidad_PEP__c,
             LEA_N_Decreto_PEP__c, LEA_N_Identificacion_PEP__c, LEA_Ocupacion_PEP__c,
             LEA_Primer_Apellido_PEP__c, LEA_Primer_Nombre_PEP__c, LEA_Puesto_Cargo_PEP__c,
             LEA_Segundo_Apellido_PEP__c, LEA_Segundo_Nombre_PEP__c, LEA_Tipo_Identif_PEP__c,
             LEA_ProductosASolicitar__c, LEA_Canales_a_utilizar__c, LEA_Servicios_a_solicitar__c,
             LEA_NoIndicaTipoMonedaProdTrans__c, LEA_DeclaracionSiProyectaManejarEfectivo__c,
             LEA_DeclaracionSiManejaOpInternacionales__c, LEA_IndicarVolMensualEstimadoTransaccion__c,
             LEA_Rango_de_Transacciones_estimadas__c, LEA_Relacion_ent_alto_riesgo__c,
             LEA_Tipo_beneficio_final__c, LEA_Relacion_de_dignatarios__c,
             Tiempo_en_Vivienda__c, LEA_Volumen_Ventas_Anual__c, LEA_Gastos_anuales__c,
             Status, LEA_SubEstado__c, LEA_Doc_Legal_No_Aprobada__c
      FROM Lead
      WHERE Id = :leadId
      LIMIT 1
    ];

    if (l.IsConverted) {
      resp.success = true;
      resp.message = 'El Lead ya está convertido.';
      return resp;
    }

    // --- Manejo de Leads con CIF previo ---
    // Se permite la conversion directa preservando el CIF en la Cuenta creada y omitiendo la llamada a Abanks


    LeadStatus ls = [
      SELECT MasterLabel
      FROM LeadStatus
      WHERE IsConverted = TRUE
      LIMIT 1
    ];
    String convertedStatus = ls.MasterLabel;

    String leadRt = (l.RecordType != null) ? l.RecordType.DeveloperName : null;

    Boolean isNatural = (leadRt == 'Candidato_Persona_Natural' || leadRt == 'Prospecto_Persona_Natural_Masivo'); // Carga masiva (KS_PasoConversion)
    Boolean isJuridica = (leadRt == 'Candidato_Persona_Juridica');

    if (!isNatural && !isJuridica) {
      resp.success = false;
      resp.message = 'RecordType del Lead no soportado para conversión controlada: ' + leadRt;
      return resp;
    }

    // --- Validación de Bloqueo por Duplicados en Cuenta existente (Solo clientes reales: PF o PJ) ---
    List<Account> existingAccs = new List<Account>();
    if (isNatural && String.isNotBlank(l.LEA_NumIdentificacion__c)) {
      existingAccs = [
        SELECT Id, Name, ACC_CIF__c
        FROM Account
        WHERE RecordType.DeveloperName = 'PersonAccount'
          AND ACC_NumIdentificacion__c = :l.LEA_NumIdentificacion__c
          AND ACC_TipoIdentificacion__c = :l.LEA_TipoIdentificacion__c
        LIMIT 1
      ];
    } else if (isJuridica && String.isNotBlank(l.LEA_RNC__c)) {
      existingAccs = [
        SELECT Id, Name, ACC_CIF__c
        FROM Account
        WHERE RecordType.DeveloperName = 'Personas_Juridicas'
          AND ACC_NumIdentificacion__c = :l.LEA_RNC__c
        LIMIT 1
      ];
    }

    if (!existingAccs.isEmpty()) {
      Account exist = existingAccs[0];
      String cifMsg = String.isNotBlank(exist.ACC_CIF__c) ? ' con CIF: ' + exist.ACC_CIF__c : ' (sin CIF)';
      String errMsg = 'No se puede convertir el candidato: Ya existe un cliente registrado ("' + exist.Name + '"' + cifMsg + '). Debe vincular las operaciones a la cuenta existente para evitar duplicados.';
      return failureResponse(leadId, errMsg, 'DUPLICATE_ACCOUNT');
    }

    // --- Blindaje obligatorio PLA + Legal para Persona Jurídica (SOL-0539) ---
    // Se preservan Leads con CIF previo migrado (LEA_CIF__c), cuya autorización gobierna VR_LEAD_BloqueoConversionLeadConCIF.
    if (isJuridica && String.isBlank(l.LEA_CIF__c)) {
      if (l.LEA_Doc_Legal_No_Aprobada__c != null && l.LEA_Doc_Legal_No_Aprobada__c > 0) {
        return failureResponse(
          leadId,
          'No se puede convertir el candidato jurídico porque existen documentos legales pendientes de aprobación.',
          'LEGAL_DOCS_PENDING'
        );
      }

      List<ProcessInstance> approvedLegal = [
        SELECT Id
        FROM ProcessInstance
        WHERE TargetObjectId = :l.Id
          AND Status = 'Approved'
          AND ProcessDefinition.DeveloperName IN (
            'Aprobacion_de_Candidatos_por_Legal',
            'Aprobacion_de_Participantes_por_Legal_2'
          )
        LIMIT 1
      ];

      if (approvedLegal.isEmpty()) {
        return failureResponse(
          leadId,
          'No se puede convertir un prospecto Persona Jurídica sin haber completado la validación y aprobación formal de PLA y Legal.',
          'LEGAL_PLA_REQUIRED'
        );
      }
    }

    List<String> missingFields = requiredFieldMessages(l, isNatural);
    if (!missingFields.isEmpty()) {
      return validationFailure(leadId, missingFields, 'REQUIRED_FIELDS');
    }

    String targetAccRtDevName = isNatural ? 'PersonAccount' : 'Personas_Juridicas';

    RecordType accRt = [
      SELECT Id, DeveloperName, IsPersonType
      FROM RecordType
      WHERE SObjectType = 'Account' AND DeveloperName = :targetAccRtDevName
      LIMIT 1
    ];

    Database.LeadConvertResult r;

    sp = Database.setSavepoint();
    try {
      // La cuenta y la conversión se revierten juntas si falla el proceso.
      Account acc = buildTargetAccount(l, accRt.Id, isNatural);
      insert acc;

      // Protección a Nivel de Sistema: Si el Lead trae un segmento no permitido para su tipo
      // (ej. segmento de PF en un Lead PJ, o segmento de empresa 8..15 en un Lead PF),
      // se sanitiza en el Lead antes de convertir para evitar que el mapeo estándar
      // Lead-to-Account falle en Database.convertLead por picklist restringido.
      if (isJuridica) {
        String sanitizedLeadSegment = sanitizeSegmentForPJ(l.LEA_Segmento__c);
        if (l.LEA_Segmento__c != sanitizedLeadSegment) {
          update new Lead(Id = l.Id, LEA_Segmento__c = sanitizedLeadSegment);
          l.LEA_Segmento__c = sanitizedLeadSegment;
        }
      } else if (isNatural) {
        String sanitizedLeadSegment = sanitizeSegmentForPF(l.LEA_Segmento__c);
        if (l.LEA_Segmento__c != sanitizedLeadSegment) {
          update new Lead(Id = l.Id, LEA_Segmento__c = sanitizedLeadSegment);
          l.LEA_Segmento__c = sanitizedLeadSegment;
        }
      }

      Database.LeadConvert lc = new Database.LeadConvert();
      lc.setLeadId(l.Id);
      lc.setConvertedStatus(convertedStatus);
      lc.setDoNotCreateOpportunity(true);
      lc.setAccountId(acc.Id);

      // Recibir la lista de errores; el savepoint sigue revirtiendo toda la operación si falla.
      r = Database.convertLead(lc, false);

      // Preservar explícitamente el Ejecutivo (OwnerId) del Lead en la Cuenta y Contacto convertidos
      if (r != null && r.isSuccess()) {
        if (r.getAccountId() != null) {
          Account accUpdate = new Account(Id = r.getAccountId());
          if (l.OwnerId != null) {
            accUpdate.OwnerId = l.OwnerId;
          }
          if (isJuridica) {
            if (String.isNotBlank(l.LEA_RNC__c)) {
              accUpdate.ACC_RNC__c = l.LEA_RNC__c.trim();
              accUpdate.ACC_NumIdentificacion__c = l.LEA_RNC__c.trim();
              accUpdate.ACC_TipoIdentificacion__c = 'RNC';
            }
            if (String.isNotBlank(l.LEA_Clasificacion_Empresa__c)) {
              accUpdate.ACC_Clasificacion_Empresa__c = l.LEA_Clasificacion_Empresa__c.trim();
            }
            if (String.isNotBlank(l.LEA_Tipo_Cliente_PJ__c)) {
              accUpdate.ACC_Tipo_Cliente_PJ__c = l.LEA_Tipo_Cliente_PJ__c.trim();
            }
          } else if (isNatural) {
            if (String.isNotBlank(l.LEA_TipoIdentificacion__c)) {
              accUpdate.ACC_TipoIdentificacion__c = l.LEA_TipoIdentificacion__c;
            }
            if (String.isNotBlank(l.LEA_NumIdentificacion__c)) {
              accUpdate.ACC_NumIdentificacion__c = l.LEA_NumIdentificacion__c;
            }
          }
          update accUpdate;
        }
        if (r.getContactId() != null && l.OwnerId != null) {
          update new Contact(Id = r.getContactId(), OwnerId = l.OwnerId);
        }
      }
    } catch (DmlException dmle) {
      System.debug(dmle.getStackTraceString());

      Database.rollback(sp);
      return dmlFailureResponse(leadId, dmle);
    } catch (Exception ex) {
      System.debug('convertLead Exception: ' + ex.getMessage());
      System.debug(ex.getStackTraceString());

      Database.rollback(sp);

      return validationFailure(leadId, new List<String>{ex.getMessage()}, ex.getTypeName());
    }

    if (!r.isSuccess()) {
      System.debug('convertLead Result: ' + r);
      List<String> messages = new List<String>();
      if (r.getErrors() != null) {
        for (Database.Error error : r.getErrors()) messages.add(error.getMessage());
      }

      Database.rollback(sp);

      return validationFailure(leadId, messages, 'CONVERT_ERROR');
    }

    return successResponse(leadId, r.getAccountId(), r.getContactId(), r.getOpportunityId());
  }

  // Refleja los campos obligatorios de las reglas de conversión vigentes.
  // Usa las etiquetas del usuario; no asigna valores ni modifica el candidato.
  @TestVisible
  private static List<String> requiredFieldMessages(Lead l, Boolean isNatural) {
    List<String> errors = new List<String>();
    addMissingFields(errors, l, 'Más información', isNatural
      ? new List<String>{'LEA_Tipo_Persona_PF__c', 'LEA_Tipo_Cliente_PF__c', 'LEA_Tipo_Vinculacion__c',
          'LEA_Tipo_Actividad__c', 'LEA_Actividad_Economica__c', 'LEA_Tipo_Sector__c'}
      : new List<String>{'ACC_Tipo_Persona_PJ__c', 'LEA_Tipo_Vinculacion__c', 'LEA_Tipo_Actividad__c',
          'LEA_Actividad_Economica__c', 'LEA_Tipo_Sector__c'});
    if (l.LEA_Tipo_Vinculacion__c == 'SIN DEFINIR') {
      errors.add('Más información: seleccione un valor de «' + leadFieldLabel('LEA_Tipo_Vinculacion__c') + '» distinto de «SIN DEFINIR».');
    }
    if (isNatural) {
      addMissingFields(errors, l, 'Datos personales', new List<String>{'LEA_PersonBirthdate__c', 'LEA_Tipo_de_vivienda__c'});
      addMissingFields(errors, l, 'Información laboral', new List<String>{'LEA_Empleo_Actual_Anterior__c',
        'LEA_Empresa__c', 'LEA_Puesto_de_trabajo__c', 'LEA_Ocupacion__c', 'LEA_Tipo_de_empleado__c',
        'LEA_Tiempo_de_empresa__c', 'LEA_Fecha_de_ingreso__c', 'LEA_Salario__c', 'LEA_Direcci_n_de_la_empresa__c'});
      addMissingFields(errors, l, 'Datos financieros', new List<String>{'LEA_Fuente_de_ingresos__c',
        'LEA_Periodo__c', 'LEA_Ingresos__c', 'LEA_Fecha_Informacion__c', 'LEA_Total_Activos__c',
        'LEA_Moneda__c', 'LEA_Ventas_Ingresos_Anuales__c', 'LEA_Patrimonio_Num__c'});
      addMissingFields(errors, l, 'Información de empleado y proveedor', new List<String>{
        'LEA_EsEmpleado_Vimenca__c', 'LEA_EsEmpleado_GrupoVimenca__c', 'LEA_EsProveedor__c'});
      if (l.LEA_TipoIdentificacion__c != 'Pasaporte') {
        addMissingFields(errors, l, 'PEP y listas de control', new List<String>{'LEA_Persona_PEP__c', 'LEA_Resultado_Validacion__c'});
      } else {
        addMissingFields(errors, l, 'Listas de control', new List<String>{'LEA_Resultado_Validacion__c'});
      }
      if (l.LEA_EsEmpleado_GrupoVimenca__c == 'SI') {
        addMissingFields(errors, l, 'Información de empleado', new List<String>{'LEA_EmpresaGrupo__c'});
      }
      if (l.LEA_Posee_Otra_Nacionalidad__c == true) {
        addMissingFields(errors, l, 'Datos personales', new List<String>{'LEA_Otra_Nacionalidad__c'});
      }
      if (l.LEA_Posee_Resid_Otro_Pais__c == true) {
        addMissingFields(errors, l, 'Datos personales', new List<String>{'LEA_Pais_Residencia_Legal__c'});
      }
      if (l.LEA_TipoIdentificacion__c == 'Pasaporte') {
        addMissingFields(errors, l, 'Identificación', new List<String>{'FirstName', 'LastName',
          'LEA_TipoIdentificacion__c', 'LEA_NumIdentificacion__c', 'LEA_Nacionalidad__c', 'LEA_Estado_Civil__c'});
      }
      if (l.LEA_Persona_PEP__c == 'SI') {
        addMissingFields(errors, l, 'Información PEP', new List<String>{'LEA_Direccion_Trabajo_PEP__c',
          'LEA_Fecha_Decreto_PEP__c', 'LEA_Institucion_Trabajo_PEP__c', 'LEA_Nacionalidad_PEP__c',
          'LEA_N_Decreto_PEP__c', 'LEA_N_Identificacion_PEP__c', 'LEA_Ocupacion_PEP__c',
          'LEA_Primer_Apellido_PEP__c', 'LEA_Primer_Nombre_PEP__c', 'LEA_Puesto_Cargo_PEP__c',
          'LEA_Segundo_Apellido_PEP__c', 'LEA_Segundo_Nombre_PEP__c', 'LEA_Tipo_Identif_PEP__c'});
      }
    } else {
      addMissingFields(errors, l, 'Datos de la empresa', new List<String>{'LEA_Nombre_Corto_Comercial__c',
        'LEA_RNC__c', 'LEA_Tipo_Organizacion__c', 'LEA_Fecha_Fundacion__c', 'LEA_Fecha_Cierre_Fiscal__c', 'LEA_Nacionalidad__c'});
      addMissingFields(errors, l, 'Clasificación de la empresa', new List<String>{'LEA_Clasificacion_Empresa__c', 'LEA_Tipo_Cliente_PJ__c'});
    }
    Set<String> nationalitiesFatca = new Set<String>{'PUERTO RICO', 'SAMOA/ISLAS SAMOA', 'SAMOA/OCCIDENTAL',
      'GUAM', 'MARIANAS DEL NORTE/ISLAS', 'ISLAS VÍRGENES (U.S)', 'ESTADOS UNIDOS'};
    if (nationalitiesFatca.contains(l.LEA_Nacionalidad__c) ||
        (isNatural && nationalitiesFatca.contains(l.LEA_Otra_Nacionalidad__c))) {
      addMissingFields(errors, l, 'Información FATCA', new List<String>{'LEA_Apellido_FATCA__c',
        'LEA_Ciudad_FATCA__c', 'LEA_Codigo_Postal_FATCA__c', 'LEA_Direccion_FATCA__c', 'LEA_Estado_FATCA__c',
        'LEA_Fecha_Expiracion_FATCA__c', 'LEA_Nombre_FATCA__c', 'LEA_N_Pasaporte_FATCA__c',
        'LEA_SSN_FATCA__c', 'LEA_TIN_FATCA__c', 'LEA_Telefono_FATCA__c', 'LEA_Nacionalidad_FATCA__c'});
    }
    addMissingFields(errors, l, 'Referencias', new List<String>{'LEA_Tipo_Referencia1__c',
      'LEA_Nombre_Referencia1__c', 'LEA_Telefono_Referencia1__c', 'LEA_Direccion_Referencia1__c',
      'LEA_Tipo_Referencia2__c', 'LEA_Nombre_Referencia2__c', 'LEA_Telefono_Referencia2__c', 'LEA_Direccion_Referencia2__c'});
    addMissingFields(errors, l, isNatural ? 'Dirección de residencia' : 'Dirección de la empresa', isNatural
      ? new List<String>{'LEA_Calle__c', 'LEA_Numero__c'}
      : new List<String>{'LEA_Calle__c', 'LEA_Numero__c', 'LEA_Pais__c', 'LEA_Provincia__c', 'LEA_Municipio__c'});
    Set<String> phoneTypes = new Set<String>{'TELÉFONO FIJO', 'TELÉFONO MÓVIL', 'TELÉFONO TRABAJO',
      'MÓVIL EN EL EXTERIOR', 'TELÉFONO EN EL EXTERIOR', 'TELÉFONO FAX'};
    Boolean hasPhone = false;
    for (Integer i = 1; i <= 3; i++) {
      if ((Boolean) l.get('LEA_Principal' + i + '__c') == true &&
          phoneTypes.contains((String) l.get('LEA_Via_de_Contacto' + i + '__c')) &&
          String.isNotBlank((String) l.get('LEA_Numero_Correo' + i + '__c'))) hasPhone = true;
    }
    if (!hasPhone) errors.add('Medios de contacto: registre un teléfono como principal y complete su número.');
    if (System.Label.Validaciones == 'Si') {
      addMissingFields(errors, l, 'Precalificación', new List<String>{'LEA_Calificacion_de_cliente__c'});
      if (phoneTypes.contains(l.LEA_Via_de_Contacto1__c) && String.isNotBlank(l.LEA_Numero_Correo1__c)) {
        addMissingFields(errors, l, 'Medios de contacto', new List<String>{'LEA_Telefonica1__c'});
      }
    }
    if (l.LEA_Vinculacion_Prevencion__c != true) {
      errors.add('Más información: marque «' + leadFieldLabel('LEA_Vinculacion_Prevencion__c') + '» antes de convertir.');
    }
    return errors;
  }

  private static String leadFieldLabel(String fieldName) {
    String label = Lead.SObjectType.getDescribe().fields.getMap().get(fieldName).getDescribe().getLabel();
    if (fieldName.endsWith('Referencia1__c')) label += ' (Referencia 1)';
    if (fieldName.endsWith('Referencia2__c')) label += ' (Referencia 2)';
    return label;
  }

  private static void addMissingFields(List<String> errors, Lead l, String section, List<String> fields) {
    List<String> labels = new List<String>();
    for (String fieldName : fields) {
      Object value = l.get(fieldName);
      if (value == null || (value instanceof String && String.isBlank((String) value))) {
        labels.add('«' + leadFieldLabel(fieldName) + '»');
      }
    }
    if (!labels.isEmpty()) errors.add(section + ': complete ' + String.join(labels, ', ') + '.');
  }

  @TestVisible
  private static ConvertResponse dmlFailureResponse(Id leadId, DmlException exceptionValue) {
    List<String> messages = new List<String>();
    for (Integer i = 0; i < exceptionValue.getNumDml(); i++) messages.add(exceptionValue.getDmlMessage(i));
    if (messages.isEmpty()) messages.add(exceptionValue.getMessage());
    return validationFailure(leadId, messages, exceptionValue.getTypeName());
  }

  @TestVisible
  private static ConvertResponse validationFailure(Id leadId, List<String> messages, String errorType) {
    List<String> details = new List<String>();
    Set<String> seen = new Set<String>();
    if (messages != null) {
      for (String message : messages) {
        String clean = String.isBlank(message) ? null : message.stripHtmlTags().trim();
        if (String.isBlank(clean) || Pattern.matches(
          '(?i)^(validation error on lead|error de validaci[oó]n en (lead|prospecto|candidato))[:.\\s]*$', clean)) continue;
        clean = clean.replaceAll('(?i)^(validation error on lead|error de validaci[oó]n en (lead|prospecto|candidato)):\\s*', '');
        // Conservar el motivo de la regla, sin las trazas técnicas que lo envuelven.
        Integer firstError = clean.indexOf('first error:');
        if (firstError >= 0) clean = clean.substring(firstError + 'first error:'.length()).trim();
        clean = clean.replaceAll('^[A-Z_]+,\\s*', '').replaceAll('(?s)\\s*(Class|Trigger)\\.[A-Za-z0-9_]+.*$', '').trim();
        Matcher fieldMatcher = Pattern.compile('\\[([A-Za-z0-9_, ]+)\\]').matcher(clean);
        List<String> fieldLabels = new List<String>();
        while (fieldMatcher.find()) {
          List<String> labels = new List<String>();
          for (String fieldName : fieldMatcher.group(1).split(',')) {
            fieldName = fieldName.trim();
            Map<String, Schema.SObjectField> fields = fieldName.startsWith('ACC_')
              ? Account.SObjectType.getDescribe().fields.getMap() : Lead.SObjectType.getDescribe().fields.getMap();
            if (fields.containsKey(fieldName)) labels.add(fields.get(fieldName).getDescribe().getLabel());
          }
          if (!labels.isEmpty()) {
            fieldLabels.addAll(labels);
            clean = clean.replace(fieldMatcher.group(0), '(campo: ' + String.join(labels, ', ') + ')');
          }
        }
        String restrictedValueMarker = 'bad value for restricted picklist field:';
        Integer restrictedValueIndex = clean.indexOf(restrictedValueMarker);
        if (restrictedValueIndex >= 0 && !fieldLabels.isEmpty()) {
          String value = clean.substring(restrictedValueIndex + restrictedValueMarker.length()).substringBefore('(campo:').trim();
          if (value.endsWith(':')) value = value.substring(0, value.length() - 1).trim();
          clean = 'El valor «' + value + '» no está permitido en «' + String.join(fieldLabels, ', ') +
            '». Seleccione una opción habilitada para el tipo de registro del cliente.';
        }
        if (String.isNotBlank(clean) && !seen.contains(clean)) {
          seen.add(clean);
          details.add(clean);
        }
      }
    }
    if (details.isEmpty()) details.add('Salesforce no devolvió el detalle de la validación. Revise los campos obligatorios del candidato y, si el error continúa, comuníquese con el administrador.');
    ConvertResponse response = failureResponse(leadId, 'No se puede convertir el candidato:\n' + String.join(details, '\n'), errorType);
    response.validationErrors = details;
    response.errorDetail = messages == null ? null : String.join(messages, '\n');
    return response;
  }

  @TestVisible
  private static Account buildTargetAccount(Lead l, Id accountRecordTypeId, Boolean isNatural) {
    Account acc = new Account();
    acc.RecordTypeId = accountRecordTypeId;
    // La marca debe estar presente cuando se ejecute el after insert de Account.
    acc.FSC_Origen_Conversion_Lead__c = true;
    if (String.isNotBlank(l.LEA_CIF__c)) {
      acc.ACC_CIF__c = l.LEA_CIF__c.trim();
      acc.Resultado_de_la_Integracion__c = 'Cliente preexistente en Core Abanks (CIF previo preservado)';
    }
    if (l.OwnerId != null) {
      acc.OwnerId = l.OwnerId;
    }

    // --- Campos Comunes de Negocio y Precalificación ---
    if (String.isNotBlank(l.LEA_Calificacion_de_cliente__c)) {
      acc.ACC_Calificacion_de_cliente__c = l.LEA_Calificacion_de_cliente__c.trim();
    }
    if (String.isNotBlank(l.LEA_Tipo_Vinculacion__c) && l.LEA_Tipo_Vinculacion__c != 'SIN DEFINIR') {
      acc.ACC_Tipo_Vinculacion__c = l.LEA_Tipo_Vinculacion__c.trim();
    }

    // Bloque: Productos, servicios y canales que solicita al Banco
    if (String.isNotBlank(l.LEA_ProductosASolicitar__c)) {
      acc.ACC_ProductosASolicitar__c = l.LEA_ProductosASolicitar__c;
    }
    if (String.isNotBlank(l.LEA_Canales_a_utilizar__c)) {
      acc.ACC_Canales_a_utilizar__c = l.LEA_Canales_a_utilizar__c;
    }
    if (String.isNotBlank(l.LEA_Servicios_a_solicitar__c)) {
      acc.ACC_Servicios_a_solicitar__c = l.LEA_Servicios_a_solicitar__c;
    }
    if (String.isNotBlank(l.LEA_NoIndicaTipoMonedaProdTrans__c)) {
      acc.ACC_NoIndicaTipoMonedaProdTrans__c = l.LEA_NoIndicaTipoMonedaProdTrans__c;
    }
    if (l.LEA_DeclaracionSiProyectaManejarEfectivo__c != null) {
      acc.ACC_DeclaracionSiProyectaManejarEfectivo__c = l.LEA_DeclaracionSiProyectaManejarEfectivo__c;
    }
    if (l.LEA_DeclaracionSiManejaOpInternacionales__c != null) {
      acc.ACC_DeclaracionSiManejaOpInternacionales__c = l.LEA_DeclaracionSiManejaOpInternacionales__c;
    }
    if (l.LEA_IndicarVolMensualEstimadoTransaccion__c != null) {
      acc.ACC_IndicarVolMensualEstimadoTransaccion__c = l.LEA_IndicarVolMensualEstimadoTransaccion__c;
    }
    if (String.isNotBlank(l.LEA_Rango_de_Transacciones_estimadas__c)) {
      acc.ACC_Rango_de_Transacciones_estimadas__c = l.LEA_Rango_de_Transacciones_estimadas__c;
    }
    if (l.LEA_Relacion_ent_alto_riesgo__c != null) {
      acc.ACC_Relacion_ent_alto_riesgo__c = l.LEA_Relacion_ent_alto_riesgo__c;
    }
    if (String.isNotBlank(l.LEA_Tipo_beneficio_final__c)) {
      acc.ACC_Tipo_beneficio_final__c = l.LEA_Tipo_beneficio_final__c;
    }
    if (String.isNotBlank(l.LEA_Relacion_de_dignatarios__c)) {
      acc.ACC_Relacion_de_dignatarios__c = l.LEA_Relacion_de_dignatarios__c;
    }

    // Datos Financieros Generales
    if (l.LEA_Fecha_Informacion__c != null) acc.ACC_Fecha_Informacion__c = l.LEA_Fecha_Informacion__c;
    if (String.isNotBlank(l.LEA_Moneda__c)) acc.ACC_Moneda__c = l.LEA_Moneda__c;
    if (l.LEA_Total_Activos__c != null) acc.ACC_Total_Activos__c = l.LEA_Total_Activos__c;
    if (l.LEA_Ventas_Ingresos_Anuales__c != null) acc.ACC_Ventas_Ingresos_Anuales__c = l.LEA_Ventas_Ingresos_Anuales__c;
    if (l.LEA_Patrimonio_Num__c != null) acc.ACC_Patrimonio_Num__c = l.LEA_Patrimonio_Num__c;

    if (isNatural) {
      String ln = (l.LastName != null) ? l.LastName.trim() : null;
      if (String.isBlank(ln))
        ln = 'Sin Apellido';
      acc.put('LastName', (ln.length() > 80) ? ln.substring(0, 80) : ln);

      if (l.FirstName != null) {
        String fn = l.FirstName.trim();
        if (!String.isBlank(fn)) {
          acc.put('FirstName', (fn.length() > 40) ? fn.substring(0, 40) : fn);
        }
      }
      acc.ACC_Segmento__c = sanitizeSegmentForPF(l.LEA_Segmento__c);

      // Datos personales y clasificación PF
      if (l.LEA_PersonBirthdate__c != null) acc.PersonBirthdate = l.LEA_PersonBirthdate__c;
      if (String.isNotBlank(l.LEA_Estado_Civil__c)) acc.ACC_Estado_Civil__c = l.LEA_Estado_Civil__c;
      if (String.isNotBlank(l.LEA_TipoIdentificacion__c)) acc.ACC_TipoIdentificacion__c = l.LEA_TipoIdentificacion__c;
      if (String.isNotBlank(l.LEA_NumIdentificacion__c)) acc.ACC_NumIdentificacion__c = l.LEA_NumIdentificacion__c;
      if (String.isNotBlank(l.LEA_Tipo_de_vivienda__c)) acc.Tipo_de_vivienda__c = l.LEA_Tipo_de_vivienda__c;
      if (String.isNotBlank(l.Tiempo_en_Vivienda__c)) acc.Tiempo_en_Vivienda__c = l.Tiempo_en_Vivienda__c;
      if (String.isNotBlank(l.LEA_Nacionalidad__c)) acc.ACC_Nacionalidad__c = l.LEA_Nacionalidad__c;
      if (String.isNotBlank(l.LEA_Tipo_Cliente_PF__c)) acc.ACC_Tipo_Cliente_PF__c = l.LEA_Tipo_Cliente_PF__c;
      if (String.isNotBlank(l.LEA_Tipo_Actividad__c)) acc.ACC_Tipo_Actividad__c = l.LEA_Tipo_Actividad__c;
      if (String.isNotBlank(l.LEA_Tipo_Sector__c)) acc.ACC_Tipo_Sector__c = l.LEA_Tipo_Sector__c;
      if (l.LEA_Actividad_Economica__c != null) acc.ACC_Actividad_Economica__c = l.LEA_Actividad_Economica__c;
      if (String.isNotBlank(l.LEA_Resultado_Validacion__c)) acc.ACC_Resultado_Validacion__c = l.LEA_Resultado_Validacion__c;
    } else {
      String ln = (l.LastName != null) ? l.LastName.trim() : null;
      if (String.isBlank(ln))
        ln = '';

      String fn = (l.FirstName != null) ? l.FirstName.trim() : null;
      if (String.isBlank(fn))
        fn = '';

      String name = fn + ' ' + ln;
      name = name.trim();
      acc.put('Name', (name.length() > 80) ? name.substring(0, 80) : name);
      if (String.isNotBlank(l.LEA_Clasificacion_Empresa__c)) {
        acc.ACC_Clasificacion_Empresa__c = l.LEA_Clasificacion_Empresa__c.trim();
      }
      if (String.isNotBlank(l.LEA_Tipo_Cliente_PJ__c)) {
        acc.ACC_Tipo_Cliente_PJ__c = l.LEA_Tipo_Cliente_PJ__c.trim();
      }
      if (String.isNotBlank(l.LEA_Tipo_Organizacion__c)) {
        acc.ACC_Tipo_Organizacion__c = l.LEA_Tipo_Organizacion__c.trim();
      }
      if (String.isNotBlank(l.ACC_Tipo_Persona_PJ__c)) {
        acc.ACC_Tipo_Persona_PJ__c = l.ACC_Tipo_Persona_PJ__c.trim();
      }
      acc.ACC_Segmento__c = sanitizeSegmentForPJ(l.LEA_Segmento__c);

      // Datos comerciales y corporativos PJ
      if (String.isNotBlank(l.LEA_Nombre_Corto_Comercial__c)) acc.ACC_Nombre_Corto_Comercial__c = l.LEA_Nombre_Corto_Comercial__c;
      if (l.LEA_Fecha_Fundacion__c != null) acc.ACC_Fecha_Fundacion__c = l.LEA_Fecha_Fundacion__c;
      if (l.LEA_Fecha_Cierre_Fiscal__c != null) acc.ACC_Fecha_Cierre_Fiscal__c = l.LEA_Fecha_Cierre_Fiscal__c;
      if (String.isNotBlank(l.LEA_Nacionalidad__c)) acc.ACC_Nacionalidad__c = l.LEA_Nacionalidad__c;
      if (String.isNotBlank(l.LEA_Tipo_Actividad__c)) acc.ACC_Tipo_Actividad__c = l.LEA_Tipo_Actividad__c;
      if (String.isNotBlank(l.LEA_Tipo_Sector__c)) acc.ACC_Tipo_Sector__c = l.LEA_Tipo_Sector__c;
      if (l.LEA_Actividad_Economica__c != null) acc.ACC_Actividad_Economica__c = l.LEA_Actividad_Economica__c;
      if (l.LEA_Volumen_Ventas_Anual__c != null) acc.ACC_Volumen_Ventas_Anual__c = l.LEA_Volumen_Ventas_Anual__c;
      if (l.LEA_Gastos_anuales__c != null) acc.Gastos_anuales__c = l.LEA_Gastos_anuales__c;
    }

    return acc;
  }

  /**
   * Sanitiza el valor de segmento para Personas Físicas.
   * Si viene en blanco o con un valor no permitido para PF (ej. segmentos de empresas 8..15),
   * homologa automáticamente al valor por defecto ('99' - Clientes Nuevos).
   */
  @TestVisible
  public static String sanitizeSegmentForPF(String leadSegment) {
    if (String.isBlank(leadSegment)) {
      return DEFAULT_PF_SEGMENT;
    }
    String trimmed = leadSegment.trim();
    if (VALID_PF_SEGMENTS.contains(trimmed)) {
      return trimmed;
    }
    return DEFAULT_PF_SEGMENT;
  }

  /**
   * Sanitiza el valor de segmento para Personas Jurídicas.
   * Si viene en blanco o con un valor no permitido para PJ (ej. segmentos de PF),
   * homologa automáticamente al valor por defecto corporativo ('99' - Clientes Nuevos).
   */
  @TestVisible
  public static String sanitizeSegmentForPJ(String leadSegment) {
    if (String.isBlank(leadSegment)) {
      return DEFAULT_PJ_SEGMENT;
    }
    String trimmed = leadSegment.trim();
    if (VALID_PJ_SEGMENTS.contains(trimmed)) {
      return trimmed;
    }
    return DEFAULT_PJ_SEGMENT;
  }

  @TestVisible
  private static ConvertResponse failureResponse(Id leadId, String message, String errorType) {
    ConvertResponse response = new ConvertResponse();
    response.leadId = leadId;
    response.success = false;
    response.message = message;
    response.errorType = errorType;
    response.errorDetail = message;
    return response;
  }

  @TestVisible
  private static ConvertResponse successResponse(Id leadId, Id accountId, Id contactId, Id opportunityId) {
    ConvertResponse response = new ConvertResponse();
    response.leadId = leadId;
    response.success = true;
    response.message = 'Conversión Exitosa';
    response.accountId = accountId;
    response.contactId = contactId;
    response.opportunityId = opportunityId;
    return response;
  }
}