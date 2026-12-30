# 📦 SOL-0536 — Análisis Final de Impacto, Manifiesto Determinista y Checklist Post-Paso

- **Proyecto / Cliente:** Banco Vimenca — War Room (`BVWAR` / `bancovimenca/war-room`)
- **Correlativo Oficial:** `SOL-0536` (registrado en `CONTROL_CORRELATIVOS.md`)
- **Rama de Trabajo:** `feature/SOL-0536-banca-seguro-legal-pagares` (creada desde `origin/develop` `db99349`)
- **Ambiente DEV Objetivo:** `vimenca-sandbox` (`vimenca--mergeqa`)
- **Ambiente QA Futuro:** `vimenca-calidad`
- **Ambiente PROD Futuro:** `vimenca-prod` *(Ojo en PROD: omitir `RecordType:ResidentialLoanApplication.FSC_Solicitud_Credito_Comercial` si aún no existe en `vimenca-prod`)*

---

## 1. 🔍 Último Análisis de Impacto Integral (Code Knowledge Graph v2 + Auditoría Live)

1. **Evitación de colisión `ALREADY_IN_PROCESS` en Banca Seguro Paralelo:**
   - En Salesforce un registro `ResidentialLoanApplication` solo admite **un `ProcessInstance` `Pending` simultáneo**. Si `FSC_BancaSeguro` quedara como `ProcessInstance` abierto mientras el crédito avanza en paralelo a `Documentación para desembolso y firmas` (`FSC_RecepcionDocsDesembolso`), `Pendiente planilla` o `Creación de crédito` (`FSC_ValidacionEnAbanks`), bloquearía el flujo posterior y al aprobar reescribiría `FSC_Subestado__c = 'Documentación para contratos'`.
   - **Solución implementada:** El carril paralelo de **Doble Intervención de Banca Seguro** (`1ª Vez: Pendiente Cotización` ➔ `Oficial: Pendiente Elección de Aseguradora` ➔ `2ª Vez: En Revisión y Aprobación de Seguro` ➔ `Aprobado / Rechazado`) se gobierna mediante `FSC_SubetapaBancaSeguro__c`, `FSC_UsuarioBancaSeguro__c` (cola `FSC_ColaBancaSeguro`), `ResidentialLoanApplicationShare` (`Private`) y validación server-side con `FSC_CP_BancaSeguro`, manteniendo **100% de retrocompatibilidad** con solicitudes históricas que ya se encuentren en `FSC_Subestado__c = 'Banca Seguro'` con `ProcessInstance` activo.
   - **Compuerta de Riesgo Pre-Desembolso:** Aunque el contrato no espera la aprobación final del seguro, el paso a `Desembolso` / ejecución de desembolso exige obligatoriamente `FSC_BancaSeguroAprobada__c = true` en los productos con Banca Seguro (`Hipotecario`, `Vehículo` y `Consumo con Garantía Hipotecaria`).

2. **Path Dinámico (`fsc_PathResidentialLoanApplication`) y Picklist Dependiente (`Status` ➔ `FSC_Subestado__c`):**
   - `fsc_PathResidentialLoanApplication` consume `getPicklistValuesByRecordType`.
   - `FSC_Subestado__c` es un Picklist restringido dependiente de `Status`. Por ello, los 2 nuevos estados (`Indicación documental Legal` y `Validación Legal Post-Firmas`) se agregan en orden cronológico tanto en `FSC_Subestado__c.field-meta.xml` (con `<valueSettings>` para `Status = 'En proceso'`) como en todos los `RecordTypes` de `ResidentialLoanApplication`.

3. **Bloqueo Post-Aprobación (`FSC_CreditoAprobadoLockService`):**
   - `FSC_CreditoAprobadoLockService` bloquea únicamente `CAMPOS_CRITICOS_SOLICITUD` en `ResidentialLoanApplication` y permite a usuarios con `FSC_CP_BancaSeguro` actualizar `FSC_Seguro__c`. Ninguno de los nuevos campos operativos (`FSC_AseguradoraElegida__c`, `FSC_SubetapaBancaSeguro__c`, `FSC_IndicacionLegalCompletada__c`, `FSC_PagareValidadoOficial__c`, `FSC_ValidacionLegalPostFirmasAprobada__c`, `FSC_FechaDesembolsoEfectivo__c`) colisiona con el lock de comité.

4. **Checklist Documental (`FSC_ChecklistDocumentos__c` & `FSC_SolicitudDeCreditoYChecklistDeDocs__c`):**
   - `FSC_CategoriaDelDocumento__c` es Picklist restringido: se añade el valor `Documentos de Banca Seguro`.
   - Se añade `FSC_RequerimientoLegal__c` (`Obligatorio` / `Opcional` / `No aplica`) en el objeto join para la etapa `Indicación documental Legal`.
   - Se añade `FSC_AreaRevisora__c` (`Control de Documentos` / `Legal` / `Banca Seguro` / `Análisis de Crédito`) en el catálogo maestro para que en `Gestionar firmas` y `Validación Legal Post-Firmas` solo se exijan y aprueben/objeten los documentos de desembolso pertenecientes al **Área Legal** (sin exigir la completitud de todo el listado de desembolso).

5. **Pagarés (Fechas en Blanco, Word por Correo en Notariales y Control Oficial en No Notariales):**
   - Las 3 plantillas VF (`FSC_PagarePDF`, `FSC_PagareConsumoSimplePDF`, `FSC_PagareComercialComplementarioPDF`) comparten `FSC_PagareComercialComplementarioCtrl`. Todas nacen con **fechas de apertura y vencimiento en blanco** antes del desembolso y se completan automáticamente al desembolsar (`FSC_FechaDesembolsoEfectivo__c` + `FSC_RegenerarPagareComplementarioQbl` ampliado a las 3 variantes preservando cláusulas editadas vía `data-legal-field`).
   - Todo **Pagaré Notarial** envía automáticamente su copia editable `.docx` por correo al Área Legal al generarse (además de al editarse), manteniendo intacto el envío `.docx` de Contratos.
   - Todos los **Pagarés No Notariales** (`SIMPLE`, `SIMPLE_FIADOR` y `COMPLEMENTARIO`) son vistos, generados, editados y validados por el **Oficial de Negocio** en la Etapa 5 (`Generación de contrato`), bloqueando definitivamente el botón *«Editar pagaré»* una vez que pulsa *«Validar pagaré»* (`FSC_PagareValidadoOficial__c = true`).

6. **Bandeja de Créditos (`FSC_CreditWorkspaceController`):**
   - Se incorporan `Indicación documental Legal`, `Validación Legal Post-Firmas`, el turno del Oficial en `Generación de contrato` (pagaré no notarial) y las tareas paralelas de `Banca Seguro` para que aparezcan en los contadores y bandejas de cada rol.

---

## 2. 📜 Manifiesto Determinista (`manifest/package-sol-0536.xml`)

| Tipo de Metadato | Componentes Incluidos |
| --- | --- |
| **ApexClass (23)** | `FSC_BancaSeguroLegalParaleloService` *(nueva)*, `FSC_BancaSeguroLegalParaleloTest` *(nueva)*, `FSC_BancaSeguroRoutingTest`, `FSC_ChecklistDocsController`, `FSC_ChecklistDocsControllerTest`, `FSC_ConsumoDocumentoResolver`, `FSC_ContentVersionTriggerHandler`, `FSC_ContratoPDFQueueableTest`, `FSC_CreditWorkspaceController`, `FSC_CreditWorkspaceControllerTest`, `FSC_DocumentacionContratosService`, `FSC_DocumentacionContratosServiceTest`, `FSC_DocumentoLegalService`, `FSC_DocumentoLegalServiceTest`, `FSC_GenerarContratoPDFQueueable`, `FSC_GenerarPagarePDF_Action`, `FSC_GenerarPagarePDF_ActionTest`, `FSC_PagareComercialComplementarioCtrl`, `FSC_RLATriggerHandler`, `FSC_RegenerarPagareComplementarioQbl`, `FSC_RlaAccionesController`, `FSC_RlaAccionesControllerTest`, `FSC_RoleAuthorizationService` |
| **ApexPage (3)** | `FSC_PagareComercialComplementarioPDF`, `FSC_PagareConsumoSimplePDF`, `FSC_PagarePDF` |
| **CustomField (11)** | `ResidentialLoanApplication`: `FSC_Subestado__c`, `FSC_SubetapaBancaSeguro__c`, `FSC_AseguradoraElegida__c`, `FSC_IndicacionLegalCompletada__c`, `FSC_PagareValidadoOficial__c`, `FSC_ValidacionLegalPostFirmasAprobada__c`, `FSC_FechaDesembolsoEfectivo__c`<br>`FSC_ChecklistDocumentos__c`: `FSC_CategoriaDelDocumento__c`, `FSC_AreaRevisora__c`<br>`FSC_SolicitudDeCreditoYChecklistDeDocs__c`: `FSC_RequerimientoLegal__c`<br>`FSC_HistorialDevolucionCredito__c`: `FSC_TipoEvento__c` |
| **RecordType (6 en DEV/QA, 5 en PROD)** | `ResidentialLoanApplication`: `FSC_Solicitud_Credito_Consumo`, `FSC_Solicitud_Credito_Hipotecario`, `FSC_Solicitud_Credito_Vehiculo`, `FSC_Solicitud_Credito_PYME`, `FSC_Solicitud_Credito_Comercial` *(solo DEV/QA si no existe en PROD)*, `TEST` |
| **Flow (1)** | `FSC_ProcesoAprobacionGestionDePagaresYContratos` *(preserva el usuario del Área Legal ya asignado desde `Indicación documental Legal`, asignando random solo cuando `ISBLANK(FSC_UsuarioPagaresYContratos__c)`)* |
| **LightningComponentBundle (2)** | `fsc_ChecklistDocs`, `fsc_RlaAcciones` |
| **PermissionSet (19)** | `FSC_Bandeja_Creditos_Access`, `FSC_PS_Administrador`, `FSC_PS_Analista_Credito`, `FSC_PS_Archivo_Custodia_Valores`, `FSC_PS_BancaSeguro`, `FSC_PS_CDD`, `FSC_PS_Captura`, `FSC_PS_Comite_Credito`, `FSC_PS_Desembolso_Creditos`, `FSC_PS_EjecucionOperaciones`, `FSC_PS_Formalizacion_Creditos`, `FSC_PS_Generacion_Pagares_Contratos`, `FSC_PS_Gerencia_Cambio_Instancia`, `FSC_PS_MantenimientoOperaciones`, `FSC_PS_Oficial_Negocio`, `FSC_PS_Prevencion_Lavado_Activos`, `FSC_PS_Recepcion_Control_Documentos`, `FSC_PS_Supervisor`, `FSC_PS_Supervisor_Legal` |

---

## 3. 📋 Actividades Manuales y Scripts Post-Despliegue (`@release-manager` Checklist)

1. **Inicialización de Catálogo Documental (`FSC_ChecklistDocumentos__c`) — Script Apex Idempotente Post-Deploy (`scripts/apex/post_deploy_sol0536_catalogo.apex`):**
   - **Clasificación `FSC_AreaRevisora__c = 'Legal'`** sobre los ítems existentes de `Documentos para desembolso` correspondientes a Pagarés firmados, Contratos firmados, Pignoración firmada, Certificados de Título, Estado Jurídico, IPI, INVI, Registro de Acreedor, Cancelación de Hipoteca, Acta de Asamblea, Certificación deuda otro banco (títulos) y Matrícula Original; dejando `Control de Documentos` en Cartas de autorización de débito y Formularios/Aprobaciones de seguro.
   - **Semilla de los 3 ítems de `Documentos de Banca Seguro`** (`1. Cotización Banca Seguro`, `2. Formularios de Aseguradoras (ZIP)`, `3. Formulario de Aseguradora Completado`) para los tipos `Solicitud de crédito hipotecario`, `Solicitud de crédito vehicular` y `Solicitud de crédito consumo con garantía hipotecaria` *(respaldado además con auto-provisión idempotente en runtime dentro de `FSC_BancaSeguroLegalParaleloService.asegurarCatalogoBancaSeguro`)*.
2. **Verificación de Flows y Procesos de Aprobación (`FlowDefinition` / `ApprovalProcess`):**
   - No se modifican Flows existentes (se preservan activos `FSC_ProcesoAprobacionBancaSeguro` y `FSC_ProcesoAprobacionGestionDePagaresYContratos` para retrocompatibilidad). Verificar vía Tooling API que ningún Flow activo haya pasado a `Draft`.
3. **Verificación de Colas y Permission Sets en Destino:**
   - Confirmar que los usuarios operativos de Banca Seguro pertenezcan a la cola `FSC_ColaBancaSeguro` y cuenten con `FSC_PS_BancaSeguro`.
   - Confirmar que los usuarios del Área Legal pertenezcan a la cola `FSC_GestionDePagaresYContratos` y cuenten con `FSC_PS_Generacion_Pagares_Contratos` (y `FSC_PS_Supervisor_Legal` / `FSC_PS_Supervisor` para reasignaciones).
4. **Ajuste de Manifiesto al promover a `vimenca-prod`:**
   - Antes del `sf project deploy validate` en `vimenca-prod`, verificar si `RecordType:ResidentialLoanApplication.FSC_Solicitud_Credito_Comercial` ya fue promovido a `vimenca-prod`; de no existir aún en `vimenca-prod`, retirar únicamente esa línea `<members>` del manifiesto productivo.
