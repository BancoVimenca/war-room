# 📋 Guía de Acciones Post-Paso — SOL-0391

- **Solución:** `SOL-0391` — Mejoras en Análisis de Crédito, Checklist Selectivo y Auditoría de Devoluciones
- **Manifiesto Único:** `manifest/package-sol-0391.xml` (34 componentes, API v62.0)
- **Documento Word Oficial:** `Banco Vimenca/03_Informes_y_Entregables/SOL_0391_Acciones_Post_Paso_y_Guia_Despliegue_Vimenca.docx`

## 1. Comando de Validación y Despliegue (QA / PROD)
```bash
sf project deploy validate \
  --manifest manifest/package-sol-0391.xml \
  --target-org <alias-destino> \
  --test-level RunSpecifiedTests \
  --tests FSC_DevolucionesCreditoAuditTest FSC_ChecklistDocsControllerTest FSC_RlaApprovalAdminServiceTest FSC_RlaApprovalAdminClientTest FSC_RlaAccionesControllerTest
```

## 2. Acciones Post-Paso Obligatorias
1. **Validar Usuario de Named Credential (`FSC_RlaApprovalAdmin`):** Confirmar que el usuario autenticado por la credencial nombrada posea perfil Admin o `FSC_PS_Administrador` para insertar registros en `FSC_HistorialDevolucionCredito__c` cuando actúe el fallback REST.
2. **Verificar FLS de Picklist y Objeto en Permission Sets:** Confirmar lectura/creación sobre `FSC_HistorialDevolucionCredito__c` y sus 8 campos (en especial `FSC_TipoEvento__c`), `ResidentialLoanApplication.FSC_CantidadDevolucionesAnalisis__c` / `FSC_FechaUltimaDevolucionAnalisis__c`, y `FSC_Excepcion__c.FSC_Observaciones_Aprobador__c` / `FSC_Paso_Observacion__c` en los 5 Permission Sets (`Analista`, `Oficial`, `Supervisor`, `Comité`, `Administrador`).
3. **Verificar Field History Tracking en `ResidentialLoanApplication`:** Confirmar si `FSC_CantidadDevolucionesAnalisis__c` y `FSC_FechaUltimaDevolucionAnalisis__c` quedaron activos dentro del límite de 20 campos del objeto.
4. **Verificar las 5 FlexiPages de Solicitud de Crédito:** Comprobar que `fsc_RlaDevolucionesAudit` se visualice en la barra lateral derecha de Consumo, Hipotecario, Vehículo, PYME y Comercial.
5. **Ejecutar Smoke Test de 5 pasos:** Botonera completa en Análisis -> `Aprobar todos` solo con adjuntos -> Revertir `Aprobado` a `Pendiente` con comentario -> Banner recordatorio en modal `Devolver a Oficial de Negocio` -> Registro visible en `Auditoría de devoluciones (1)`.
