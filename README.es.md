<div align="center">

[English](README.md) · **Español**

<img src="assets/logo.svg" width="112" alt="Logo de macOS SSD Monitor">

# macOS SSD Monitor

**La salud de todos los SSD conectados a tu Mac, en el terminal.**<br>
Datos SMART, temperatura, velocidad e histórico, del disco interno y de los externos.

![macOS](https://img.shields.io/badge/macOS-27-14121f?logo=apple) ![Bash](https://img.shields.io/badge/bash-3.2%2B-15803d?logo=gnubash&logoColor=white) ![Licencia](https://img.shields.io/badge/licencia-MIT-b45309)

<img src="assets/dashboard-es.png" width="760" alt="Panel con tres discos y el menú de opciones">

<sub>Todas las capturas usan discos inventados.</sub>

</div>

## Qué hace

- **Encuentra tus discos solo**: el interno, los NVMe por Thunderbolt o USB4 y los USB. No hay nada que configurar, aunque macOS les cambie el número `diskN`.
- **La salud de un vistazo**: estado SMART, desgaste, errores, TRIM, espacio libre y una puntuación sobre 100.
- **Temperatura**, en directo o a lo largo del tiempo.
- **Tests de velocidad** con `dd` o [`fio`](https://github.com/axboe/fio).
- **Histórico** de cada disco, con tendencias y avisos.
- **Time Machine**: fecha de la última copia y cuántas hay. Nunca escribe en ese disco.
- **Monitor de desconexiones** para discos externos que se desconectan sin motivo aparente.
- **Español e inglés**, según el idioma de tu Mac.

## Instalación

```sh
git clone https://github.com/4ndymcfly/macos-ssd-monitor.git
cd macos-ssd-monitor
./install.sh
```

El instalador comprueba los requisitos, enseña los discos que encuentra y te ofrece añadir los alias. Necesita [smartmontools](https://www.smartmontools.org) y `jq` (las versiones recientes de macOS lo incluyen), y te ofrece instalarlos con [Homebrew](https://brew.sh). `fio` es opcional.

Hecho y probado en macOS 27 con Apple Silicon; no se ha probado en otras versiones.

## Uso

```sh
./ssd-dashboard.sh                               # menú interactivo
./quick-check.sh                                 # todos los discos, de un vistazo
./check-datos-ssd.sh --disk=fotos                # análisis completo
./check-datos-ssd.sh --disk=fotos --fio --size=8    # y un test de velocidad con 8 GB
./track-ssd-history.sh                           # guarda los datos de hoy
./view-history.sh                                # tendencias
```

`--disk=` admite un nombre, un número, `internal`, `external` o `all`. Los discos externos se llaman como su volumen.

<table>
<tr>
<td width="50%" valign="top"><img src="assets/quick-check-es.png" alt="Verificación rápida de tres discos"><br><b>Verificación rápida</b></td>
<td width="50%" valign="top"><img src="assets/full-analysis-es.png" alt="Análisis completo de un disco NVMe externo"><br><b>Análisis completo</b></td>
</tr>
<tr>
<td valign="top"><img src="assets/history-es.png" alt="Histórico con una gráfica de temperatura"><br><b>Histórico</b></td>
<td valign="top"><img src="assets/speed-test-es.png" alt="Test de velocidad con fio"><br><b>Test de velocidad</b></td>
</tr>
</table>

### Alias

`./setup-aliases.sh` añade estos a tu `.zshrc` (o `.bash_profile`), después de hacer una copia. Con `--remove` los quita.

| Alias | | Alias | |
|---|---|---|---|
| `ssd` | panel | `ssd-fio` | test de velocidad con `fio` |
| `ssd-quick` | verificación rápida | `ssd-track` | guarda los datos de hoy |
| `ssd-check` | análisis completo | `ssd-history` | tendencias |
| `ssd-speed` | test de velocidad con `dd` | | |

### Ajustes (opcional)

Copia [`config.example.sh`](config.example.sh) como `config.local.sh` para cambiar el nombre de los discos, elegir el idioma o guardar los datos en otra carpeta.

## Conviene saber

- **SMART no está disponible por USB**: macOS no deja que `smartctl` lo lea. Esos discos sí muestran espacio, velocidad y Time Machine. Las cajas NVMe Thunderbolt y USB4 sí funcionan.
- **Los tests de velocidad escriben en el disco**: 1 GB por defecto, y solo después de preguntar (salvo que uses `--yes`). El archivo temporal se borra aunque pulses Ctrl+C. Los tests pequeños miden sobre todo la caché del disco; usa `--size=8` o más para ver la velocidad sostenida.
- `dd` necesita `sudo` para vaciar la caché del sistema antes de leer. `fio` no.
- **Los números de serie no se muestran**, tampoco en los informes exportados, para que puedas compartirlos. Puedes activarlos en los ajustes.
- **La puntuación es un criterio mío**, no un estándar: baja con un estado SMART fallido, errores, desgaste, calor o poca reserva.
- Todo se queda en tu Mac: no se envía nada a ningún sitio.

## Cambios en la 2.4

- Los discos se detectan solos; antes había que editar `config.sh` a mano. Ese archivo ahora es `lib.sh`, y tus ajustes van en `config.local.sh`.
- Interfaz en inglés además de en español.
- Nuevo: tests con `fio`, `--size`, temperatura en directo y estado de Time Machine.
- SMART se lee en JSON, así que ya no se pierden datos con algunos formatos regionales.
- Corregido: la tabla del histórico salía vacía (usaba un comando que macOS no tiene) y los alias acababan en el archivo equivocado si usabas zsh.

Tu `logs/ssd-history.csv` sigue sirviendo, pero los discos pueden cambiar de nombre. Usa `DISK_NAMES` para conservar los de antes.

## Pruebas

```sh
tests/run.sh        # todos los scripts, en los dos idiomas, con discos simulados
```

## Créditos

[smartmontools](https://www.smartmontools.org) lee los datos SMART y [fio](https://github.com/axboe/fio) hace las mediciones.

## Licencia

[MIT](LICENSE)
