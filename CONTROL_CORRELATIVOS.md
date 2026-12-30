# Control de correlativos

| Correlativo oficial | Fecha | Alcance | Estado |
| --- | --- | --- | --- |
| SOL-0193 | 2026-12-16 | Homologación Línea Financiera / Monto Comité. Asignado por request_correlative para BVWAR. | Desplegado y verificado en MergeQA, Calidad y Producción; homologación completada. |
| SOL-0194 | 2026-12-19 | Fix BVWAR-678 (#00100952): envío de rlaId en IPActualizarCrearSolicitudCreditoConsumo1 y limpieza de Ids huérfanos en fsc_loanApplicantManager para evitar solicitudes sin LoanApplicant. | En progreso (MergeQA validado; promoviendo a Calidad y Producción). |
| SOL-0195 | 2026-12-30 | Fix Flow `Case_Notificar_Cierre_Caso`: valida `$Record.CreatedBy.IsActive = true` y agrega Fault Path en `Enviar_Notificacion_Cierre` para evitar error `recipientIds debe ser activo` al cerrar casos creados por usuarios inactivos. | En desarrollo (validando en vimenca-sandbox / MergeQA). |
