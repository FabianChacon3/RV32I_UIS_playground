# Plan de organización del repositorio

## Diagnóstico

- El repositorio contiene un monociclo, un pipeline y diferentes campañas de corrección, verificación y caracterización. El pipeline depende de módulos ubicados en `core/monociclo`.
- Los informes de cada fase fueron consolidados en cuatro guías y los documentos originales se archivaron con sus huellas SHA-256. Los directorios por campaña siguen siendo necesarios para ejecutar pruebas y comprobar las evidencias.
- Cinco módulos auxiliares (`and32`, `or32`, `xor32`, `or1`, `zero_extend_comp`) dejaron de formar parte de los diseños vigentes. Sus versiones medidas se conservan byte a byte en `tests/optimizacion/Resultados/referencia.zip`. Cuatro se necesitan para la equivalencia con la ALU anterior.
- Las ramas `FC-Version` y `revert-1-FC-Version` estaban integradas en `main`. `JB-Version` contenía un commit exclusivo de desarrollo anterior, descartado tras confirmación del responsable del repositorio.

## Organización aplicada

| Directorio | Responsabilidad |
| --- | --- |
| `core/` | RTL vigente, identificación de tops, dependencias y parámetros. |
| `tests/` | Banco de pruebas, programas, ejecutores e índice de campañas. |
| `docs/` | Arquitectura, verificación, optimización, reproducción y diagramas. |
| `docs/historico/` | Entregas RTL originales y documentos archivados. |
| `docs/auditoria/`, `docs/correcciones/` | Evidencias y parches de las auditorías iniciales. |

Se retiraron los cinco módulos auxiliares del árbol activo. La equivalencia formal obtiene los módulos de referencia de su archivo original y los verificadores de evidencias consultan esa copia cuando encuentran una ruta retirada. Se conservan los hashes publicados y los módulos RTL que implementan ambos procesadores.

## Orden de trabajo y mantenimiento

1. Identificar los tops y sus dependencias antes de modificar RTL o mover archivos.
2. Ejecutar regresiones dirigidas y comparar los retiros con Spike. Comprobar los dos modos de memoria y los efectos de excepciones e IRQ cuando se modifica el pipeline.
3. Repetir las propiedades formales afectadas y, cuando corresponda, la campaña ISA acotada.
4. Repetir síntesis, emplazamiento y ruteo si cambian las rutas o los recursos. Registrar configuración, dispositivo, versión de las herramientas y hashes de fuentes.
5. Actualizar las guías y los enlaces a evidencias. Mantener las ejecuciones de trabajo en `tests/pipeline/build/` y publicar solamente resultados identificados con su configuración.
6. Integrar el desarrollo en `main` y retirar ramas concluidas cuando se confirme que sus cambios están integrados o han sido expresamente descartados.

## Comprobaciones tras la reorganización

| Comprobación | Resultado de la revisión del 29 de diciembre de 2026 |
| --- | --- |
| Monociclo, XSim y riscv-tests | 418 comprobaciones dirigidas y 84 ejecuciones aprobadas. |
| Auditoría del pipeline, XSim | 68 de 68 comprobaciones del RTL vigente aprobadas. |
| Pipeline frente a trazas archivadas de Spike | 66 programas aprobados en cada modo de memoria, con saltos en E y anticipación en D. |
| Verificadores de evidencias existentes | Aprobados, incluidas las evidencias formales y de implementación. |
| Comparador de trazas | 5 pruebas unitarias aprobadas. |
| Documentación | Enlaces locales comprobados y hashes de los 24 documentos archivados verificados. |

Se prepararon las 62 configuraciones de la campaña formal y se comprobó que todas sus fuentes existen. Docker no estaba disponible para ejecutar de nuevo el motor de demostración. La auditoría de esta reorganización utiliza los resultados formales registrados y las nuevas regresiones XSim.

## Pendientes de investigación

- Validar ambos diseños en hardware físico con las restricciones de la placa elegida.
- Repetir la implementación con el período objetivo correspondiente a la frecuencia interna estimada antes de usarla como frecuencia operativa.

Consulta el [índice de pruebas](../tests/README.md) y la [reproducción](REPRODUCCION.md) para los comandos y evidencias.
