# Comparacion diferencial con Spike

Este flujo ejecuta los mismos ELF RV32I en el monociclo y en Spike, el modelo ISA de RISC-V. La versión exacta se fija al construir el simulador. [Spike](https://github.com/riscv-software-src/riscv-isa-sim) · [Dockerfile](Dockerfile)

La comparacion es por instrucciones terminadas y se realiza despues de las ejecuciones, a partir de sus trazas. No es una cosimulacion DPI ni compara ciclos entre implementaciones.

```mermaid
flowchart LR
  ELF[ELF RV32I] --> RTL[XSim: RV32I y RV32_loader]
  ELF --> ISS[Spike oficial]
  RTL --> CSV[Traza arquitectonica CSV]
  ISS --> LOG[Registro de retiros]
  CSV --> CHECK[Comparador por instruccion]
  LOG --> CHECK
  CHECK --> RESULT[PASS o primera discrepancia]
```

## Resultado verificado

La corrida completo **42 programas en ambos tops: 84 comparaciones PASS y 24 468 instrucciones comparadas** (12 234 por top). Los diez controles negativos fueron detectados y los cinco tests unitarios del comparador pasaron. No fue necesario modificar el RTL.

![Comparacion diferencial](Capturas/comparacion_spike.png)

## Reproducir

Requiere las herramientas del flujo `tests/riscv`, Docker Desktop iniciado y acceso a Internet para la primera construccion de Spike. La compilacion de Spike puede tardar varios minutos. No se instala software dentro de Windows ni se modifica el RTL.

Desde la raiz del repositorio:

```powershell
git submodule update --init -- tests/riscv/vendor/riscv-tests
python tests/spike/run.py --build-spike
```

Para otra ubicacion del compilador, recoger las trazas con `python tests/riscv/run.py --trace --toolchain <bin>` y despues usar `python tests/spike/run.py --reuse-rtl`.

Las siguientes ejecuciones reutilizan la imagen local:

```powershell
python tests/spike/run.py
```

Para comparar trazas ya recogidas, sin volver a simular:

```powershell
python tests/spike/run.py --reuse-rtl
```

Esta ultima opcion exige que los hashes del RTL, los bancos, las trazas y los ELF coincidan con el manifiesto de la corrida. Los cambios requieren recoger trazas nuevas.

## Condiciones del entorno

- GCC compila los programas con `-march=rv32i -mabi=ilp32`.
- Spike usa `--isa=RV32I_zicclsm --priv=m -m0:65536 --pc=0 --disable-dtb --no-dm --log-commits`.
- `--no-dm` desactiva el modulo de debug de Spike, cuyo mapa predeterminado ocupa `0x0000..0x0fff` y se solaparia con la RAM de este core. No modifica la ejecucion de las instrucciones RV32I.
- `Zicclsm` habilita el tratamiento de cargas/almacenes desalineados en esta revision de Spike, para igualar la politica de DMEM del core y ejecutar `ma_data`. No se generan instrucciones adicionales.
- Se inicia directamente en PC=0 sin ROM de arranque, DTB, proxy kernel ni programa de startup diferente del ELF.
- Los registros del banco se inicializan a cero. Codigo, datos y direccion `tohost=0xf000` son los mismos del flujo RV32I existente.
- El contenedor recibe solo el directorio de ELF, en modo lectura, y ejecuta las pruebas sin red. Se comprueba la revisión de sus fuentes antes de comparar.
- Se ejecutan 42 programas, incluidos accesos desalineados, en los dos tops del monociclo. `fence_i` y el pipeline mantienen sus exclusiones anteriores.

## Que se comprueba

| Campo | Observacion |
| --- | --- |
| `pc` | Direccion de la instruccion ejecutada. |
| `insn` | Palabra de instruccion, procedente de cada implementacion. |
| `next_pc` | PC real del RTL tras el flanco, contrastado con el siguiente retiro de Spike. |
| `rd`, `rd_value` | Registro destino y valor realmente almacenado tras el flanco; x0 se normaliza a cero. |
| `mem_kind` | Ausencia de acceso, carga o almacen. |
| `mem_addr`, `mem_size` | Direccion y tamano del acceso. El tamano de carga se obtiene de la instruccion de referencia, porque el log de Spike solo presenta su direccion. |
| `mem_value` | Bytes realmente escritos en DMEM frente al dato de almacen de Spike. Para cargas, el dato se comprueba mediante la escritura del registro destino. |

Spike ejecuta N+1 instrucciones: N son las observadas en el RTL y la adicional aporta el PC posterior a la última instrucción comparada. Se exige que la instrucción N sea la escritura PASS en `tohost`; no se descartan prefijos ni se buscan instrucciones coincidentes para ocultar diferencias. Una cantidad incorrecta de retiros produce un fallo.

El comparador se prueba con cinco tests unitarios y controles negativos sobre trazas reales: se modifica cada uno de los nueve campos y se elimina una instruccion. Cada mutacion debe producir un fallo. Estos controles comprueban sensibilidad del comparador; no representan inyeccion de defectos en el hardware.

## Evidencias

- [Resumen](Resultados/resumen.json): resultado, número de instrucciones comparadas, revisión e imagen de Spike, comandos y hashes.
- [Resultados por programa y top](Resultados/resultados.csv).
- [Trazas completas](Resultados/evidencias.zip): 84 CSV RTL y 42 logs Spike.

`primera_discrepancia.json` se genera si la comparacion encuentra un fallo, con el programa, campo, instruccion y valores distintos. La ejecucion termina con error y no declara PASS.

Las imagenes y fuentes de construccion locales de Spike no se versionan. El Dockerfile fija el codigo fuente y la imagen base; el resumen registra la identidad de la imagen usada. Los paquetes del sistema se resuelven al construir, por lo que no se afirma reproducibilidad binaria de la herramienta.

## Limites

La observacion cubre estado arquitectonico accesible en estos programas. No compara todos los registros ni toda la memoria en cada paso, ni comprueba escrituras colaterales en posiciones nunca observadas. No se afirma verificacion formal, cobertura completa del ISA, traps, CSRs, interrupciones, caches, estados iniciales aleatorios o cierre de timing.

La ejecucion anterior de RV32I verificaba las autocomprobaciones de los programas y consistencia entre tops. Esta etapa agrega una referencia ISA independiente; el RTL sigue siendo el mismo y cualquier discrepancia nueva requiere investigacion.
