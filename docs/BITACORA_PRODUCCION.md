
### Registro de Despliegue - 26/11/2026 03:31 AM
- **Cliente / Proyecto:** Banco Vimenca / War Room
- **Ambiente Destino:** Producción (`vimenca-prod`)
- **Identificador:** `SOL-0369` (Bandeja Operativa Multirrol de Créditos)
- **Deploy ID:** `0AfVT000001OPKr0AO` (Quick Deploy via Validation `0AfVT000001OPJF0A4`)
- **Componentes promovidos:** `FSC_CreditWorkspaceController`, `FSC_CreditWorkspaceControllerTest`
- **Resumen de la Ejecución:** Éxito (`Status: Succeeded`).
  1. Se ajustó la resolución de turnos y métricas en `Recepción de documentos – Análisis` para atribuir el turno operativo al Oficial de Negocios (`Owner.Name`), liberando la bandeja de los analistas de crédito de solicitudes devueltas para completar recaudos en sucursal.
  2. Se corrigió el filtro de `mis_casos` para evitar que comités o analistas anteriores sigan viendo solicitudes históricas devueltas a otras fases (`SOL-CRED-00048`).
  3. Se incorporó la resolución recursiva de grupos públicos anidados en colas, permitiendo a gerentes de crédito como Altagracia Gonzalez ver y dictaminar sus excepciones asignadas (`SOL-CRED-00071`).
  4. Tests unitarios aprobados al 100% y smoke test operativo en Producción.

### Registro de Despliegue - 26/11/2026 03:42 AM
- **Cliente / Proyecto:** Banco Vimenca / War Room
- **Ambiente Destino:** Producción (`vimenca-prod`)
- **Identificador:** `SOL-0369` (Módulo de Dictamen Directo de Aprobaciones en Bandeja de Créditos)
- **Deploy ID:** `0AfVT000001OPO50AO` (Quick Deploy via Validation `0AfVT000001OPMT0A4`)
- **Componentes promovidos:** `FSC_CreditWorkspaceController`, `FSC_CreditWorkspaceControllerTest`, `fsc_CreditApplicationsWorkspace` (LWC)
- **Resumen de la Ejecución:** Éxito (`Status: Succeeded`).
  1. Se implementó la nueva pestaña prioritaria **"⚡ Mis Aprobaciones Pendientes"** en la Bandeja de Créditos, filtrando exclusivamente las solicitudes y excepciones con workitem activo asignado al usuario o sus colas.
  2. Se habilitó la acción contextual en fila **"⚡ Dictaminar Aprobación"** que abre un modal modal para registrar comentarios y ejecutar el dictamen (**Aprobar** o **Rechazar**) en 1 clic directamente sobre `Approval.process`, sin tener que navegar fuera de la bandeja ni entrar a vistas satélites.
  3. Cobertura de tests unitarios al 100% (3/3 passing) y verificación post-despliegue en producción.

### Registro de Despliegue - 26/11/2026 01:58 PM
- **Cliente / Proyecto:** Banco Vimenca / War Room
- **Ambiente Destino:** Producción (`vimenca-prod`)
- **Identificador:** `SOL-0369` (Inclusión de Solicitudes con Aprobación en Borrador para Dictamen Directo)
- **Deploy ID:** `0AfVT000001ORJR0A4` (Quick Deploy via Validation `0AfVT000001ORHp0AO`)
- **Componentes promovidos:** `FSC_CreditWorkspaceController`, `FSC_CreditWorkspaceControllerTest`
- **Resumen de la Ejecución:** Éxito (`Status: Succeeded`).
  1. Se eliminó la restricción `Status = 'En proceso'` en el filtro de la pestaña `aprobaciones` y en el conteo del KPI `misPendientesDirectos`, permitiendo que aprobadores clave (como Sayris Heredia en PLA / Cumplimiento para `SOL-CRED-00061`) visualicen y dictaminen directamente las solicitudes de crédito que tienen procesos de aprobación activos aun cuando se encuentren en estado `Borrador` (`Completando información`).
  2. Se actualizaron los tests unitarios (`FSC_CreditWorkspaceControllerTest`) validando los métodos de dictamen y filtros en todos los roles con 100% de éxito (3/3 passing).
  3. Desplegado exitosamente en `vimenca-sandbox` (MergeQA), `vimenca-calidad` (QA) y `vimenca-prod` (Producción).


### Registro de Despliegue - 27/11/2026 02:59 AM
- **Cliente / Proyecto:** Banco Vimenca / War Room (`BVWAR`)
- **Ambiente Destino:** Producción (`vimenca-prod`)
- **Identificador:** `SOL-0389` (Incorporación de Botón "Generar actas para comité" con Flow Embebido en Bandeja de Créditos)
- **Cadena de Custodia Git:** `commit 892fc08` | PR #94 (`feature/SOL-0389-boton-generar-actas-comite ➔ develop`) | PR #95 (`develop ➔ qa`) | Release PR #19 (`qa ➔ main`)
- **Deploy IDs:**
  - DEV (`vimenca-sandbox`): `0AfVC00000PSkMT0A1` (`3/3` tests aprobados, cobertura `86%`)
  - Calidad (`vimenca-calidad`): Dry-Run `0AfVD00000M4piP0AR` ➔ Quick Deploy `0AfVD00000M4joK0AR`
  - Producción (`vimenca-prod`): Dry-Run `0AfVT000001OTJd0AO` ➔ Quick Deploy `0AfVT000001OTLF0A4`
- **Componentes promovidos:** `FSC_CreditWorkspaceController`, `FSC_CreditWorkspaceControllerTest`, `fsc_CreditApplicationsWorkspace` (LWC)
- **Resumen de la Ejecución:** Éxito (`Status: Succeeded`).
  1. Se incorporó en la cabecera superior de `fsc_CreditApplicationsWorkspace` el botón **"Generar actas para comité"**, visible dinámicamente para todos los usuarios/roles con permiso efectivo sobre el generador `FSC_ActaComitePDF` (`SetupEntityAccess`) y sincronizado con el selector de simulación de roles para Administradores.
  2. Al hacer clic, se despliega in-place un modal SLDS embebiendo `<lightning-flow flow-api-name="FSC_Descargar_Actas_para_Comite">`, permitiendo seleccionar la fecha, previsualizar/editar y descargar el PDF del acta sin abandonar la Bandeja de Créditos ni perder los filtros activos.
  3. Se homologó íntegramente en el repositorio Git la versión productiva con la pestaña `⚡ Mis Aprobaciones Pendientes` y el modal de dictamen rápido. Smoke Test post-despliegue verificado al 100% en Producción.


### Registro de Despliegue - 01/12/2026 01:08 PM
- **Cliente / Proyecto:** Banco Vimenca / War Room (`BVWAR`)
- **Ambiente Destino:** Producción (`vimenca-prod`)
- **Identificador:** `SOL-0430` (Separación de Aprobaciones de Comité/Instancias vs Excepciones en Bandeja de Créditos)
- **Cadena de Custodia Git:** `commit 00e5c2f` | PR #133 (`feature/SOL-0430-separar-excepciones-vs-comite-aprobaciones ➔ develop`, `5e93a1b`) | PR #134 (`develop ➔ qa`, `88aed04`) | Release PR #19 (`qa ➔ main`)
- **Deploy IDs:**
  - DEV / MergeQA (`vimenca-sandbox`): `0AfVC00000PWUsb0AH` (`4/4` tests aprobados, cobertura `95%`)
  - Calidad (`vimenca-calidad`): Dry-Run `0AfVD00000MAC1d0AH` ➔ Quick Deploy `0AfVD00000MACG90AP`
  - Producción (`vimenca-prod`): Dry-Run `0AfVT000001Os8L0AS` ➔ Quick Deploy `0AfVT000001Os9x0AC`
- **Componentes promovidos:** `FSC_CreditWorkspaceController`, `FSC_CreditWorkspaceControllerTest`, `fsc_CreditApplicationsWorkspace` (LWC), `manifest/package-sol-0430.xml`
- **Resumen de la Ejecución:** Éxito (`Status: Succeeded`).
  1. Se restringió la pestaña **`⚡ Mis Aprobaciones Pendientes` (`aprobaciones`)** exclusivamente a procesos de Comité de Crédito e Instancias de Gerencia/Supervisión (`FSC_ComiteDeCredito`, `FSC_SupervisorDeCredito`, `FSC_InstanciasAprobacionCredito` y `FSC_InstanciasCreditoComercial`, excluyendo el paso operativo `Analista`).
  2. Las solicitudes con excepciones pendientes (`FSC_Excepcion__c` / `FSC_ExcepcionesDeCredito` y `FSC_Excepcion_Buro`) dejaron de mezclarse en `⚡ Mis Aprobaciones Pendientes` y se consolidaron en la pestaña **`🏛️ Excepciones & Comités` (`comite`)**, conservando allí su `workitemId`, el botón de dictamen rápido e integración con `FSC_ExcepcionTriggerHandler.setRejectionContext` para rechazos.
  3. Smoke Test verificado en Producción sobre el usuario Altagracia Gonzalez Abad (`005VT00000KxR2HYAV`): los créditos con excepción `SOL-CRED-00144` y `SOL-CRED-00159` ya no aparecen en `⚡ Mis Aprobaciones Pendientes` y se visualizan en `🏛️ Excepciones & Comités` con sus ítems accionables, mientras que sus instancias reales de comité/gerencia (`SOL-CRED-00181`, `SOL-CRED-00178`) permanecen en `⚡ Mis Aprobaciones Pendientes`.


### Registro de Despliegue - 01/12/2026 05:57 PM
- **Cliente / Proyecto:** Banco Vimenca / War Room (`BVWAR`)
- **Ambiente Destino:** Producción (`vimenca-prod`)
- **Identificador:** `SOL-0431` (Exclusión de Excepciones Devueltas `Observada` de la Pestaña `Excepciones & Comités`)
- **Cadena de Custodia Git:** `commit 20f3a97` | PR #139 (`feature/SOL-0431-excluir-excepciones-devueltas ➔ develop`, `747269a`) | PR #140 (`develop ➔ qa`, `9a26d0c`) | Release PR #19 (`qa ➔ main`)
- **Deploy IDs:**
  - DEV / MergeQA (`vimenca-sandbox`): `0AfVC00000PWuwj0AD` (`4/4` tests aprobados, cobertura `95%`)
  - Calidad (`vimenca-calidad`): Dry-Run `0AfVD00000MAM4E0AX` ➔ Quick Deploy `0AfVD00000MAha50AD`
  - Producción (`vimenca-prod`): Dry-Run `0AfVT000001OuoT0AS` ➔ Quick Deploy `0AfVT000001Ouq50AC`
- **Componentes promovidos:** `FSC_CreditWorkspaceController`, `FSC_CreditWorkspaceControllerTest`, `manifest/package-sol-0431.xml`
- **Resumen de la Ejecución:** Éxito (`Status: Succeeded`).
  1. Se corrigió el filtro de excepciones activas en `FSC_CreditWorkspaceController` (`getWorkspaceMetrics` y `getCreditApplications`) para considerar únicamente excepciones con `FSC_Estado__c = 'Pendiente'` y sin condición devuelta al cliente (`String.isBlank(FSC_Condicion__c)`), excluyendo las excepciones en estado `Observada` que ya fueron devueltas al Oficial de Negocio para subsanar.
  2. Smoke Test verificado en Producción: el crédito `SOL-CRED-00159` (cuya excepción `EXC-0017` fue devuelta con observaciones al Oficial `JOHENRY ESPINAL GARCIA`) ya no figura en `🏛️ Excepciones & Comités` ni suma al KPI de excepciones en trámite, quedando asignado en `📥 Recepción & Buró` hasta su subsanación y reenvío.


### Registro de despliegue — 16/12/2026 — SOL-0193

- **Proyecto:** Banco Vimenca / War Room (`BVWAR`).
- **Resultado:** desplegado y verificado en MergeQA, Calidad y Producción.
- **Cambio:** homologar Línea Financiera conserva el Monto Comité histórico vacío; se mantienen los cálculos financieros, el relleno ante borrado explícito del monto y los bloqueos de aprobación. Se preservó la última clase recuperada de los tres ambientes.
- **Manifiesto:** `manifest/package-sol-0193-homologacion.xml`; solo `FSC_RLATriggerHandler` y `FSC_LineaFinancieraCommitteeTest`. Otros commits existentes de la promoción Git no ampliaron el despliegue Salesforce.
- **Código:** commit `4011906d63a2d7da39b41e87150e978e3a8282d7`; PRs #309 y #311; compatibilidad de checks #312; promoción qa #310 y main #304 (merge `3cb3d0fcfcb6acbff38e4f66eb0f06c1518bd477`).
- **Validaciones:** 18/18 pruebas aprobadas por ambiente, 0 errores; cobertura 370/425 (87,06%).

| Ambiente | Validación | Despliegue final | Estado |
| --- | --- | --- | --- |
| MergeQA | 0AfVC00000PmfaL0AR | 0AfVC00000Pmfor0AB | Succeeded |
| Calidad | 0AfVD00000MUiQL0A1 | 0AfVD00000MUia10AD | Succeeded |
| Producción | 0AfVT000001PuMb0AK | 0AfVT000001PuOD0A0 | Succeeded |

- **Verificación:** mismos cuerpos de clases en los tres ambientes y en Git main, considerando la normalización del salto final de Salesforce. HTTP 200 autenticado en los tres; verificación de API y código, sin afirmar una prueba manual completa de interfaz.
- **Homologación final en producción:** SOL-CRED-00148 cambió exclusivamente Línea Financiera a `73 - EMPLEADOS TODOPAGO`; el Monto Comité permaneció nulo. Control transaccional de los otros 372 campos editables, sin diferencias. Se completaron las 142 homologaciones autorizadas, incluidas las 90 iniciales.
- **Cuadre final:** 364 créditos; las 158 líneas informadas coinciden con el catálogo de 356 opciones; cero valores sin homologar; se conservaron 348 Producto Banco y 348 Sub-Aplicación vacíos. Desde el control previo a este despliegue solo se modificó la línea de SOL-CRED-00148.
- **Segunda opinión:** revisión con Groq solicitada por el usuario, contrastada por el revisor principal y complementada con la prueba de borrado explícito del monto.
- **Permisos temporales:** retiradas las cuatro asignaciones de validación en sandboxes. Sin cambios a permisos productivos ni a permission sets.
- **Hallazgo previo fuera de alcance:** la regresión amplia mantiene fallos por `ACTIVO` no admitido en Account.ACC_Estado__c; reproducidos con código anterior en producción (test 707VT00004C8Phs). No se modificó ese catálogo.
- **Evidencia:** `docs/SOL-0193-homologacion/resultados.json`; respaldos y controles con datos de registros se conservan localmente fuera de Git.
