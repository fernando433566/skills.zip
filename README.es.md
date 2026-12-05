# Skills.zip

**Usa cientos de skills sin pagarlas en cada prompt.**
Skills.zip guarda tus skills "comprimidas" fuera del contexto del agente y deja que este busque y abra solo la que necesita, cuando la necesita. Hecho para [pi coding agent](https://pi.dev).

[English](README.md)

## El problema

pi implementa el estándar [Agent Skills](https://agentskills.io/specification). Al arrancar recorre sus carpetas de skills (`~/.agents/skills`, packages...) y mete en el system prompt **el nombre, la descripción y la ruta de cada skill**. El cuerpo de una skill solo se lee cuando se usa, pero ese catálogo se paga **en cada sesión, uses las skills o no**.

Unas pocas skills no son problema; cientos sí. En una instalación real con unas 400 skills, una sola colección de seguridad (79 skills con descripciones largas) añadía unos **13.500 tokens** a cada sesión, y un package grande decenas de miles más. Además del coste, un catálogo enorme hace que el modelo elija peor la skill adecuada.

`disable-model-invocation: true` no lo resuelve: impide que el modelo elija la skill por su cuenta, pero la documentación de pi no indica que la quite del catálogo de arranque. La única forma de que una skill no cueste nada es no cargarla.

## Cómo funciona

```
 arranque de pi                          cuando una tarea necesita una skill
 ──────────────                          ───────────────────────────────────
 ~/.agents/skills/                       agente: python3 -I ~/skills-zip/search.py react testing
   skills-zip/SKILL.md   <- solo se        -> las 8 mejores coincidencias (~500 tokens)
                            carga esta   agente: cat <ruta>/SKILL.md
                            (~150 tokens)  -> la sigue como una skill cargada
 ~/skills-zip/           <- pi NO la
   CATALOG.md               recorre
   <coleccion>/<skill>/SKILL.md
   external.conf  -> skills de packages de pi, se quedan donde están
```

1. **Una skill-router pequeña** (`skills-zip`) es lo único que se carga al arrancar. Su descripción le dice al agente que la use antes de tareas técnicas, cuando se pregunte si existe una skill para algo y cuando le pidan añadir o mover skills.
2. **Las skills reales viven en `~/skills-zip`**, una carpeta que pi no recorre, así que no cuestan nada al arrancar.
3. **`CATALOG.md`** indexa todas las skills guardadas (`nombre | descripción | ruta`). El agente nunca lo lee entero: **`search.py`** ordena las coincidencias (ponderación IDF y reducción simple de terminaciones) y muestra solo las 8 mejores, unos 2 KB.
4. El agente **lee el `SKILL.md` elegido con sus herramientas de archivos** y lo sigue. Una skill es solo texto (más `references/` y `scripts/` opcionales), así que no hace falta registrarla en pi.
5. Opcionalmente, un bloque en **`AGENTS.md`** hace que el agente busque en Skills.zip por iniciativa propia antes de trabajos especializados.

Skills.zip empieza **vacío**: lo llenas con tus skills.

## Requisitos

- [pi coding agent](https://pi.dev)
- `bash`, `git`, `python3`
- `node` (para validar el YAML de las skills con el mismo paquete `yaml` que usa pi; pi necesita Node 22+)

## Instalación

```bash
git clone https://github.com/fernando433566/skills.zip.git
cd skills.zip
./install.sh --agents-md     # quita --agents-md si no quieres que toque AGENTS.md
```

Después haz `/reload` en pi. El instalador:

- copia los scripts a `~/skills-zip` (cámbialo con `--home DIR` o `SKILLS_ZIP_HOME`),
- escribe la skill-router en `~/.agents/skills/skills-zip/SKILL.md`,
- con `--agents-md`, añade un bloque marcado a `~/.pi/agent/AGENTS.md` (hace copia de seguridad; si lo vuelves a ejecutar, reemplaza el bloque en vez de duplicarlo).

Tras un `git pull`, vuelve a ejecutar `./install.sh` para actualizar los scripts; las skills guardadas se conservan.

## Uso

Puedes hacerlo todo pidiéndoselo al agente ("añade `owner/repo` a Skills.zip", "pasa mis skills a Skills.zip", "¿hay alguna skill para X?"). La skill-router le indica qué comandos usar. A mano:

### Buscar una skill

```bash
python3 -I ~/skills-zip/search.py sql injection
python3 -I ~/skills-zip/search.py react testing -n 15
```

Las descripciones suelen estar en inglés, así que las palabras clave en inglés funcionan mejor.

### Añadir skills nuevas

```bash
bash ~/skills-zip/add_skill.sh owner/repo --dry-run          # descarga, valida y deja una copia en /tmp para revisarla
bash ~/skills-zip/add_skill.sh owner/repo                    # todas las skills del repo
bash ~/skills-zip/add_skill.sh owner/repo@nombre-skill       # una skill (formato skills.sh)
bash ~/skills-zip/add_skill.sh https://github.com/owner/repo/tree/main/skills/foo
bash ~/skills-zip/add_skill.sh /ruta/a/skill/local --collection mias
```

El instalador valida cada `SKILL.md` con el parser YAML de pi, rechaza nombres duplicados (`--replace` para sobrescribir), lista los scripts que traiga para que los revises, apunta el origen en `SOURCES.tsv` y regenera el índice. Las skills son contenido de terceros: revísalas antes de instalarlas.

### Pasar a Skills.zip las skills que ya tienes

Skills sueltas (por ejemplo en `~/.agents/skills`):

```bash
bash ~/skills-zip/add_skill.sh ~/.agents/skills/una-skill --move --dry-run
bash ~/skills-zip/add_skill.sh ~/.agents/skills/una-skill --move
```

`--move` copia la skill a Skills.zip y borra la original, así pi deja de cargarla. Si apuntas a una carpeta con varias skills, las mueve todas.

Las skills que vienen de un **package de pi** (`packages` en `~/.pi/agent/settings.json`) no se mueven, porque al actualizar el package volverían. En su lugar:

```bash
python3 -I ~/skills-zip/import_package.py --list
python3 -I ~/skills-zip/import_package.py "git:github.com/owner/repo" --dry-run
python3 -I ~/skills-zip/import_package.py "git:github.com/owner/repo"
```

**Las skills que pertenecen a una extensión no pueden ir a Skills.zip.** Cuando un package trae una extensión, sus skills suelen ser el manual de las herramientas y comandos de esa extensión (por ejemplo, una skill `scheduled-tasks` que explica las tools `scheduled_tasks` de la extensión). Si no se cargan, la extensión sigue ahí, pero el modelo ya no sabe cuándo ni cómo usarla. Esa dependencia no se puede detectar de forma fiable mirando el código, así que `import_package.py` **se niega con los packages que traen extensión** y muestra las herramientas y comandos que registra. Si tienes claro que la extensión no necesita sus skills (por ejemplo, solo añade hooks o un comando de diagnóstico), confírmalo con `--allow-extension`. `add_skill.sh --move` también se niega a mover skills de dentro de la carpeta de un package.

Para packages sin extensión (o confirmados con `--allow-extension`), esto reescribe la entrada de ese package en `settings.json` con la forma objeto y `"skills": []`, que [pi documenta](https://github.com/earendil-works/pi/blob/main/packages/coding-agent/docs/packages.md) como "no cargar ese tipo": el package conserva sus extensions, prompts (comandos `/`) y themes, y solo dejan de cargarse sus skills. Las carpetas de skills del package se añaden a `external.conf`, así que se pueden seguir buscando desde Skills.zip. Se hace copia de seguridad de `settings.json`; `--revert` lo deshace.

Haz `/reload` en pi después de mover skills.

### Otros comandos

```bash
bash ~/skills-zip/regen.sh        # regenera CATALOG.md (los scripts ya lo hacen solos)
```

`external.conf` lista carpetas extra que indexar sin copiarlas (`Etiqueta=/ruta`, una por línea).

## Archivos

| Ruta | Qué es |
|---|---|
| `~/.agents/skills/skills-zip/SKILL.md` | La skill-router, la única que se carga al arrancar |
| `~/skills-zip/CATALOG.md` | Índice de todas las skills guardadas (generado) |
| `~/skills-zip/<coleccion>/<skill>/` | Skills guardadas |
| `~/skills-zip/external.conf` | Carpetas extra que indexar (packages de pi, etc.) |
| `~/skills-zip/SOURCES.tsv` | De dónde viene cada skill añadida |
| `~/skills-zip/search.py` | Búsqueda ordenada, N mejores resultados |
| `~/skills-zip/add_skill.sh` | Añadir o mover skills |
| `~/skills-zip/import_package.py` | Pasar a Skills.zip las skills de un package de pi |
| `~/skills-zip/validate.cjs` | Valida el frontmatter de los SKILL.md con el parser YAML de pi |
| `~/skills-zip/regen.sh`, `gen_catalog.py` | Generan el índice |

## A tener en cuenta

- **Los modelos pequeños o gratuitos** a veces se saltan la instrucción de buscar primero. El bloque de `AGENTS.md` ayuda; también puedes decirle "busca en Skills.zip ...".
- **Cuidado con el YAML:** pi interpreta el frontmatter de forma estricta. Una `description` sin comillas que contenga `: ` falla con "Nested mappings are not allowed in compact mappings". Pon la descripción entre comillas.
- pi avisa de las descripciones de más de 1024 caracteres. Dentro de Skills.zip ya no importa (no se cargan al arrancar), y el índice las recorta.
- Si tu `AGENTS.md` limita dónde puede escribir el agente, el bloque que añade `--agents-md` incluye la excepción necesaria para Skills.zip.
- Las skills que pertenecen a una extensión se quedan cargadas: ver [Pasar a Skills.zip las skills que ya tienes](#pasar-a-skillszip-las-skills-que-ya-tienes).
- `npx skills update` puede reinstalar en `~/.agents/skills` una skill que hayas sacado de ahí, si la instalaste con `npx skills`.

## Desinstalar

```bash
./uninstall.sh
```

Quita la skill-router y el bloque de `AGENTS.md`, y deja `~/skills-zip` donde está. Si usaste `import_package.py`, ejecútalo antes con `--revert` para cada package.

## Licencia

[MIT](LICENSE)
