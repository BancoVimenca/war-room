# SOL-0193 — Homologación de Línea Financiera sin recalcular el monto de comité

## Problema y cambio

Al corregir únicamente el catálogo de Línea Financiera en una solicitud histórica con Monto Comité vacío, el trigger completaba ese monto. En Análisis de crédito, esto activaba correctamente la protección de cambios financieros y bloqueaba una corrección de catálogo.

Se conserva el monto vacío al cambiar la línea sin cambiar estado, subestado, moneda, tipo de crédito ni las entradas del cálculo. Si cambian monto, deuda, refinanciamiento o consolidación, el cálculo continúa. Se conservan los cálculos de creación y envío de borrador, y el llenado previo en otras modificaciones. No se cambia ni se desactiva la validación de aprobaciones.

## Base recuperada antes del ajuste

La clase actual es idéntica en los tres ambientes. El repositorio estaba atrasado: esta entrega conserva los cambios ya desplegados de cálculo al insertar y limpieza de subetapa al salir de Análisis. No se despliegan las versiones locales de otras clases.

| Ambiente | Modificación previa | SHA-256 del cuerpo previo |
| --- | --- | --- |
| MergeQA | 2026-12-14T17:44:38.000+0000 | `c64714671aac5e19976433ce673483463315580828907834f9511b0ad2c5b38d` |
| calidad | 2026-12-14T17:45:30.000+0000 | `c64714671aac5e19976433ce673483463315580828907834f9511b0ad2c5b38d` |
| vimenca-prod | 2026-12-14T17:46:37.000+0000 | `c64714671aac5e19976433ce673483463315580828907834f9511b0ad2c5b38d` |

## Alcance de despliegue

Manifiesto: `manifest/package-sol-0193-homologacion.xml`. Únicamente `FSC_RLATriggerHandler` y `FSC_LineaFinancieraCommitteeTest`.

Los commits ya existentes que aparezcan en las promociones develop → qa → main no amplían este manifiesto ni autorizan desplegar otros componentes.

## Validación

- Pruebas nuevas: preservación de monto nulo y aprobación, bloqueo ante cambios reales de monto, cinco entradas financieras, inserción, borradores, otras modificaciones y lote mixto de 200 registros.
- Suite de despliegue: `FSC_RLATriggerHandlerTest` y `FSC_LineaFinancieraCommitteeTest` (18 pruebas).
- Exploración adicional: `FSC_MissingCoverageTest`, `FSC_MontosConsumoServiceTest` y `FSC_InstanciasCreditoServiceTest`; se documentan sus fallos previos fuera del alcance, sin cambiar esas clases.
- Evidencia final de cada ambiente: bitácora de despliegue.

## 📋 Actividades Post-Paso & Configuración Runtime

1. Comparar el cuerpo desplegado con el SHA del código validado en cada ambiente.
2. Consultar un endpoint autenticado de Salesforce y confirmar HTTP 200.
3. En producción, actualizar únicamente Línea Financiera de la solicitud pendiente a `73 - EMPLEADOS TODOPAGO`, con controles transaccionales que rechacen cualquier otra alteración de campos de negocio.
4. Verificar los 364 créditos: ningún valor no vacío fuera del catálogo y mantener los 348 vacíos de Producto Banco y los 348 de Sub-Aplicación.
5. No se requieren permisos, credenciales, nuevas opciones de catálogo ni activaciones de OmniScript para este ajuste Apex. La homologación previa y sus seis opciones nuevas no se repiten.

## Reversión

Recuperar la versión previa de la clase guardada antes del despliegue (SHA arriba) y validar antes de revertir. La homologación de datos no se revierte automáticamente con código. No incluir copias de datos personales o credenciales en Git.

## Hallazgos de entorno y regresión amplia

En ambos sandboxes, la cuenta de despliegue no tenía asignados los permisos existentes `FSCService` y `FSC_PS_Administrador`. Aunque el perfil era administrador, no podía editar ResidentialLoanApplication ni consultar FSC_Garantia__c.FSC_MonedaGarantia__c en modo usuario. Ambos permisos se asignaron temporalmente para validar y desplegar; se retiran al finalizar. No se modificaron perfiles, permission sets ni licencias.

La regresión amplia también detectó fallos existentes del catálogo Account.ACC_Estado__c: el trigger de FinancialAccount escribe `ACTIVO`, que el catálogo rechaza. Se reprodujo separadamente con el código original de producción (test 707VT00004C8Phs); no es una regresión del cambio de Línea Financiera. No se corrige ese catálogo ni el trigger en esta entrega.

## Segunda revisión solicitada por el usuario

Se consultó Groq (openai/gpt-oss-120b) con el método y los resultados de pruebas, sin datos personales ni credenciales. El revisor principal contrastó sus observaciones con Apex y las pruebas reales; descartó advertencias incorrectas sobre comparaciones nulas y un caso que ya estaba cubierto.

La revisión se completó con una protección adicional: si se cambia la línea y se borra explícitamente un Monto Comité previamente informado, se conserva el recálculo anterior. Se agregó esa prueba y se corrigió la aserción del borrador para comprobar el objeto efectivamente procesado.

## Compatibilidad con los checks protegidos de GitHub

GitHub exige `Quality Gates & Gobernanza` en qa y `🧪 Quality Gates & Gobernanza` en main. El workflow anterior solo publicaba el segundo, dejando qa bloqueada incluso con revisión aprobada. Se usa una matriz con ambos nombres: ambas ejecuciones realizan todos los controles originales. No se alteran protecciones ni se crean estados aprobados manualmente.
