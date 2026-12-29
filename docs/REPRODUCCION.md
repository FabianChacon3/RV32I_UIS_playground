# Reproducción

Esta guía reúne los comandos para repetir la configuración vigente en carpetas de trabajo independientes. Los resultados publicados permanecen en los directorios Resultados de cada prueba.

## Herramientas

| Herramienta | Uso |
| --- | --- |
| Git | Descargar las fuentes y el submódulo de riscv-tests. |
| Python 3 | Ejecutar bancos, comparar resultados y generar informes. |
| GCC y binutils RISC-V | Compilar los programas RV32I. |
| Vivado / XSim 2024.2 | Simulación RTL, síntesis, emplazamiento y ruteo. |
| Docker Desktop | Spike y las herramientas formales Yosys, SymbiYosys y Yices. |
| Matplotlib | Regenerar las gráficas de resultados. |
| draw.io Desktop | Abrir y editar los archivos de diagramas. |

La primera preparación de las fuentes externas y las imágenes Docker requiere acceso a Internet. Las ejecuciones formales usan una imagen fijada por el ejecutor y se realizan con la red deshabilitada. Los ejecutores permiten indicar la ubicación de GCC mediante --toolchain.

Inicia una copia de trabajo desde PowerShell.

```powershell
git clone https://github.com/FabianChacon3/RV32I_UIS_playground.git
cd RV32I_UIS_playground
git submodule update --init -- tests/riscv/vendor/riscv-tests
$salida = 'tests/pipeline/build/revision'
```

## 1. Monociclo

```powershell
python tests/riscv/run.py --trace --output "$salida/monociclo"
```

Prepara las instrucciones de riscv-tests y ejecuta los dos tops, la regresión y las comprobaciones de carga. Para preparar el modelo de referencia Spike en el entorno local se utiliza:

```powershell
python tests/spike/run.py --build-spike
```

## 2. Pipeline, configuración optimizada

Los parámetros seleccionan el comparador directo, la detección especializada de IMEM y la suma de dirección de DMEM. Los ejecutores de comparación utilizan los ELF y las trazas de referencia archivados en el proyecto.

```powershell
python tests/saltos/run.py --branch-fast 2 --fast-imem --fast-dmem --output "$salida/pipeline_bram"
python tests/saltos/run.py --async-memory --branch-fast 2 --fast-imem --fast-dmem --output "$salida/pipeline_asincrono"
python tests/optimizacion/dirigidas.py --sync-memory --branch-fast 2 --fast-imem --fast-dmem --output "$salida/dirigidas"
```

El ejecutor de simulación compara los modos de salto en E y anticipado en D. El tercer comando ejecuta las pruebas de excepciones, memoria e IRQ.

## 3. Verificación formal vigente

Con Docker Desktop en ejecución:

```powershell
python tests/pipeline/formal/run.py --branch-fast 2 --fast-imem --fast-dmem --only pipeline pipeline_early pipeline_imem_sync pipeline_dmem_sync instruction rvfi_retire machine_events alu_equiv --output "$salida/formal"
python tests/pipeline/formal/isa.py --coherent-imem --depth 16 --jobs 4 --branch-fast 2 --fast-imem --fast-dmem --output "$salida/isa"
python tests/pipeline/formal/wrapper.py --output "$salida/wrapper"
```

Los resultados formales conservan las fuentes instrumentadas, las propiedades, las configuraciones y las trazas generadas por la herramienta. La comprobación ISA utiliza un límite de 16 ciclos y profundidad 17.

## 4. Síntesis y temporización

La implementación integrada del pipeline para XC7A35T utiliza un período objetivo de 15 ns y 64 KiB por memoria.

```powershell
python tests/caracterizacion/sintesis.py --top RV32I_Pipe_IRQ --mode integrated --bits 16 --sync-memory --branch-fast 2 --fast-imem --fast-dmem --output "$salida/sintesis"
```

Las alternativas de comparación se obtienen modificando --branch-fast (0, 1 o 2) y habilitando IMEM y DMEM de forma incremental. Los comandos de las campañas históricas están en el [archivo de informes](historico/informes_documentacion.zip).

## 5. Comprobación de las evidencias publicadas

```powershell
python tests/temporizacion/verificar.py
python tests/optimizacion/resumir.py --historical
```

El primero verifica la configuración vigente, los hashes de fuentes y evidencias, las simulaciones y los resultados formales. El segundo verifica el conjunto histórico de optimización de memoria, ALU y CSR.

Las gráficas de temporización y de intervenciones se pueden regenerar a partir de los informes originales de Vivado con:

```powershell
python tests/temporizacion/analizar.py
python tests/temporizacion/comparar.py
```

Los archivos .drawio editables y las imágenes correspondientes están en [diagramas](diagramas). Las figuras 1 a 4 describen las interfaces, rutas de datos y control. La figura 5 muestra la evolución de la ruta crítica.

## 6. Organización y archivo histórico

| Ubicación | Contenido |
| --- | --- |
| [core/monociclo](../core/monociclo) y [core/pipeline](../core/pipeline) | RTL vigente. |
| [docs/entregas](entregas) | Informes académicos originales. |
| [docs/historico](historico) | RTL de la entrega inicial y archivo de documentación detallada. |
| [docs/auditoria](auditoria) y [docs/correcciones](correcciones) | Ondas, observaciones y parches de las auditorías originales. |
| [docs/referencias](referencias) | Material de referencia, tabla de instrucciones, notas y XDC heredado de Arty Z7-20. |
| [tests](../tests) | Ejecutores y resultados de las pruebas y experimentos. |

El archivo [informes_documentacion.zip](historico/informes_documentacion.zip) contiene los 24 Markdown anteriores, con sus rutas originales y un inventario de hashes SHA-256. Para consultar una fase concreta se puede abrir el informe correspondiente dentro del ZIP. Si se necesita recorrer sus enlaces originales, se puede extraer el archivo en una copia de trabajo separada que contenga las evidencias del repositorio. La documentación vigente se concentra en las cuatro guías, el README principal y los índices de [cores](../core/README.md) y [pruebas](../tests/README.md). El [plan de organización](ORGANIZACION.md) documenta la estructura y su mantenimiento.

La carpeta local _Local y los directorios build quedan fuera del repositorio. El XDC heredado debe adaptarse a la placa y a los puertos del diseño seleccionado antes de generar un bitstream físico.

[Inicio](../README.md) · [Arquitectura](ARQUITECTURA.md) · [Verificación](VERIFICACION.md) · [Optimización](OPTIMIZACION.md)
