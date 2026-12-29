# RV32I UIS Playground

Dos procesadores de 32 bits desarrollados en el proyecto de Arquitectura de Computadores de la Universidad Industrial de Santander. El trabajo parte de un monociclo y un pipeline de cinco etapas, que fueron auditados, corregidos, verificados y optimizados para estudiar su comportamiento y su coste en hardware.

![Figura 1. Interfaces de los cores](docs/diagramas/interfaces.png)

[Diagrama editable](docs/diagramas/interfaces.drawio)

## Los dos diseños

| Monociclo | Pipeline |
| --- | --- |
| Una instrucción por ciclo con memoria asíncrona. | Varias instrucciones en ejecución simultánea. |
| Dos tops, RV32I y RV32_loader. | Dos tops, RV32I_Pipe y RV32I_Pipe_IRQ. |
| [Core monociclo](core/monociclo/README.md) · [Ruta de datos](docs/diagramas/monociclo.png) | [Core pipeline](core/pipeline/README.md) · [Ruta de datos](docs/diagramas/pipeline.png) |

## Resultados principales

| Comprobación o medición | Resultado |
| --- | --- |
| Monociclo y cargador, riscv-tests | 42 programas por top, 84 ejecuciones aprobadas |
| Pipeline frente a Spike | 66 programas, 22.057 instrucciones retiradas por configuración |
| Pipeline, excepciones, memoria e interrupciones | 39 escenarios aprobados |
| Pipeline, ISA formal acotada | 41 comprobaciones y 37 objetivos de cobertura aprobados |
| Pipeline con BRAM, área | 1.506 LUT |
| Pipeline con BRAM, frecuencia interna estimada | 70,58 MHz |

La implementación del pipeline cumple las restricciones de temporización a 66,67 MHz en el dispositivo FPGA seleccionado. Los 70,58 MHz son una estimación del ruteo. La ejecución en una placa física sigue pendiente.

![Evolución de área y temporización del pipeline](tests/temporizacion/Resultados/comparacion_optimizaciones.png)

## Verificación y reproducción

Desde la raíz del repositorio, comprueba las evidencias publicadas.

```powershell
python tests/temporizacion/verificar.py
python tests/optimizacion/resumir.py --historical
```

El [índice de pruebas](tests/README.md) presenta las campañas y la [guía de reproducción](docs/REPRODUCCION.md) reúne los comandos de simulación, verificación formal e implementación.

## Documentación

| Guía | Contenido |
| --- | --- |
| [Arquitectura](docs/ARQUITECTURA.md) | Tops, puertos, rutas de datos, memoria y control del flujo. |
| [Verificación](docs/VERIFICACION.md) | Problemas encontrados, correcciones, pruebas y evidencias. |
| [Optimización](docs/OPTIMIZACION.md) | Área, rendimiento, comparación con Ibex y ruta crítica. |
| [Reproducción](docs/REPRODUCCION.md) | Herramientas, comandos y organización de los experimentos. |
| [Organización](docs/ORGANIZACION.md) | Auditoría de la estructura y plan de mantenimiento. |

Los [informes académicos de entrega](docs/entregas) y el [archivo de informes históricos](docs/historico/informes_documentacion.zip) permiten consultar el desarrollo completo. Los resultados originales permanecen junto a las pruebas que los generaron.

## Estructura

- [core](core) — fuentes RTL de ambos procesadores.
- [docs](docs) — guías, diagramas editables y documentación de la entrega.
- [tests](tests) — pruebas, ejecutores y evidencias reproducibles.

Las carpetas de trabajo local y los talleres están excluidos por Git.
