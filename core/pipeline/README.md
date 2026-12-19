# Core pipeline RV32I

`RV32I_Pipe` ejecuta en orden en cinco etapas. Conserva sus puertos de reloj, reset, carga de instrucciones y periférico. El RTL original y sus módulos están en [el histórico](../../docs/historico/pipeline).

```mermaid
flowchart LR
    F["F · Lectura de instrucción"] --> D["D · Decodificación y operandos"]
    D --> E["E · ALU y saltos"]
    E --> M["M · Acceso a memoria"]
    M --> W["W · Escritura y retiro"]
    M -. "Reenvío de resultados disponibles" .-> E
    W -. "Reenvío y bypass" .-> D
    W -. "Reenvío" .-> E
    E -. "Salto tomado: redirigir F e invalidar D y E" .-> F
```

Cada etapa tiene un bit de validez. Si una carga tiene un consumidor inmediato, se detienen F y D durante un ciclo y se inserta una burbuja en E. Un salto tomado se resuelve en E y anula las dos instrucciones más jóvenes. Las etapas M y W avanzan en ambos casos.

El pipeline reutiliza los módulos de ALU, decodificación, banco de registros y memorias de [core/monociclo](../monociclo). La lista exacta de fuentes está en [el ejecutor de pruebas](../../tests/pipeline/run.py). El top se elabora como `RV32I_Pipe`.

IMEM y DMEM tienen 64 KiB cada una con `MEM_ADDR_BITS=16`. El PC y las direcciones son de 32 bits. El periférico conserva la ventana de `0x400` a `0x7ff`. La carga por puertos comienza en PC cero. Con `WE_mem=1` se escribe una palabra de `WD_mem` por flanco y avanza el PC de carga. Aplica Reset al terminar para ejecutar desde cero.

Consulta el [reporte de pruebas y rendimiento](../../tests/pipeline/README.md) para reproducir los fallos originales y verificar la versión corregida contra Spike.
