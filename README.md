# Shinobi Fighters

Jogo de luta 2D estilo Naruto Mobile (briga de rua com profundidade) para Android, feito em **Godot 4.4** (renderizador Compatibility).
Inspiração: Street Fighter / KOF, com Kakashi [Anbu] e Sasuke vindos do release `ninjas` do
[Shinobi](https://github.com/WanderlanLima/Shinobi) (exportação do Shinobi Sprite Studio).

## Baixar

**APK mais recente:** https://github.com/WanderlanLima/Shinobi-Fighters/releases/latest/download/ShinobiFighters.apk

Todas as versões ficam em [Releases](https://github.com/WanderlanLima/Shinobi-Fighters/releases).

## Atualização automática

- Cada push na `main` roda o workflow `APK Android (build e release)`, que gera o APK e publica o
  release `v1.0.<número da execução>`. Mudanças só em `.md` ou `tools/` não geram build.
- Ao abrir, o jogo consulta o release mais recente; se for mais novo que o instalado, a tela
  inicial mostra **Nova versão — Baixar**, que abre o download. O APK novo instala por cima.
- Para isso, todas as versões precisam da mesma assinatura. Cadastre em
  Settings → Secrets and variables → Actions:
  `ANDROID_KEYSTORE_BASE64` (o keystore em base64), `ANDROID_KEYSTORE_USER` (alias) e
  `ANDROID_KEYSTORE_PASSWORD`. Sem eles o workflow usa uma chave temporária e avisa.
  Guarde o arquivo `.keystore` em lugar seguro: perdê-lo impede atualizar quem já instalou.

## O que tem

Estilo **Naruto Mobile** (Tencent): briga de rua 2D com profundidade, como Turtles in Time.

- **Arena com profundidade**: o joystick move para os lados e para cima/baixo. Golpes só acertam
  quem está na mesma faixa de profundidade, então dá para desviar trocando de faixa. Quem está mais
  à frente é desenhado por cima, e a sombra marca o chão durante o pulo.
- **Lutadores**: Kakashi Hatake [Anbu] e Sasuke Uchiha (release `ninjas` do Shinobi), Sasuke
  Uchiha [Clássico] (Naruto Mobile, via Shinobi-Fighters-Extractor) e Abigail Williams
  (personagem MUGEN de Stardust Style).
  **Sasuke Uchiha [Clássico]** (ninja 90003) vem do
  [Shinobi-Fighters-Extractor](https://github.com/WanderlanLima/Shinobi-Fighters-Extractor):
  combo de 4 golpes, Shishi Rendan, Katon: Gōkakyū no Jutsu e Chidori (com o vídeo do especial).
- **Ataque** em combo (Kakashi 2 golpes, Sasuke 3; o último lança), ataque aéreo.
- **Jutsu 1 / Jutsu 2** com recarga (5 s / 8 s): Substituição: Explosão de Fumaça e
  Arte da Espada: Estocada (Kakashi); Lâmina Chidori e Katon: Gōkakyū no Jutsu (Sasuke).
- **Ougi** com 4 pontos de luta (ganhos ao acertar e ao apanhar): Espada Relâmpago Dupla / Kirin,
  com cut-in no ponto exato do jogo original (vídeo do Sasuke, retrato do Kakashi).
- **Substituição (替身术)** no lugar da defesa, recarga de 9 s: deixa um tronco e reaparece atrás
  do oponente, saindo de combos.
- **Ponto de impacto**: cada `hitEvent` do Spine vira um acerto no frame certo; a área de acerto vem
  dos pixels do frame, medida a partir do corpo. Antes das habilidades o ninja dá um shunshin até a
  distância em que o efeito acerta o alvo, como no jogo original.
- **Impacto**: hitstop, tremor de câmera, faíscas e anéis de choque, corte diagonal, flash no
  atingido, contador de HITS, câmera lenta no K.O.
- **Partida**: melhor de 3 rounds, timer de 99 s, CPU com 3 dificuldades (alinha a faixa, desvia
  trocando de faixa e usa substituição), modo Treino (sem recarga e ougi sempre pronta).
- **Controle de tela**: joystick flutuante + ATAQUE, JUTSU 1, JUTSU 2 (com contagem da recarga),
  OUGI (anel de pontos), PULO e SUBST. Também funciona com teclado e gamepad.

## Controles no PC

| Ação | Tecla |
|---|---|
| Andar (lados e profundidade) | W A S D (ou setas) |
| Pular | Espaço |
| Correr | toque duplo para frente |
| Ataque (repetir = combo) | J |
| Jutsu 1 | K |
| Jutsu 2 | L |
| Ougi | I |
| Substituição | U ou Shift |
| Pausa | Esc / P |

## Abrir e gerar o APK

1. Abra a pasta no Godot 4.4 (Importar → `project.godot`).
2. No editor: Projeto → Exportar → Android. Configure o SDK Android e um keystore em
   Editor → Configurações do Editor → Exportação → Android, e instale os export templates.
3. Ou deixe o GitHub gerar: suba esta pasta como repositório. O workflow
   `.github/workflows/android.yml` baixa Godot + templates, cria um keystore de debug e publica
   o APK como artefato da execução (Actions → APK Android).

O pacote é `com.wanderlanlima.shinobifighters`, paisagem, tela cheia. Para a Play Store, troque o
keystore de debug por um de release.

## Estrutura

```
project.godot / export_presets.cfg
scenes/            title, select, battle (cada uma só com o script raiz; a UI é montada em código)
scripts/global/    game.gd (opções, mapa de teclas), fighter_db.gd (fighter.json → SpriteFrames), sfx.gd
scripts/fighter/   fighter.gd (estados e golpes), player_controller.gd, ai_controller.gd
scripts/battle/    battle.gd (hits, rounds, câmera, ultimate), stage.gd (arena), fx.gd (partículas)
scripts/ui/        hud.gd, touch_controls.gd, overlay.gd (anúncios, cut-in, pausa, resultado), title, select
assets/fighters/<id>/  atlas_N.png, fighter.json, sfx/, artes, ultimate.ogv (gerados)
tools/build_fighters.py  conversor da exportação do Studio para o jogo
tests/input_test.tscn    teste que simula o jogador (walk, combo, pulo, chakra, especial, defesa)
```

## Como os sprites do Studio são usados

A exportação traz `animacoes/<anim>/frames/*.png` com o pivô dos pés em
`<anim>_spritesheet.json → meta.anchor.pivotPxX/Y` e os golpes em `meta.eventsMs.hitEvents`.
Os spritesheets originais chegam a 12 285 px de largura, acima do limite das GPUs de celular, então
`tools/build_fighters.py`:

1. corta cada animação em golpes (ex.: `attack` de 49 frames vira `l1` 6–20, `l2` 30–40, `l3` 41–48);
2. recorta a transparência de cada frame, reduz as animações grandes (especial 0,4–0,5×,
   ultimate 0,35–0,5×) e empacota tudo em atlas de até 2048 px;
3. corrige o pivô dos frames grandes: os PNGs individuais de algumas habilidades vêm maiores que a
   célula do spritesheet (ultimate do Sasuke ×1,91, Katon ×1,48), e o pivô do JSON vale para a célula;
   lê do esqueleto Spine o deslocamento do corpo (slot `L0`) em cada frame, para o lutador andar junto
   com o corpo (dash do Kakashi), e mede a distância do efeito para o shunshin antes das habilidades;
   troca o trecho de cut-in da ultimate (vídeo MP4 ou faixa preta desenhada) pelo cut-in do jogo;
4. converte o `hitEvents` em hits com dano (`damagePercent`), frame e hitbox;
5. copia sons das animações e vozes, retrato, arte de close e converte o MP4 para Ogg Theora.

No Godot, cada frame é uma `AtlasTexture` com `margin` que devolve o tamanho da célula original,
então o pivô continua valendo; o sprite é desenhado com `offset = -pivô × escala` e escala
`1,45 / escala_do_atlas`.

Para regenerar ou adicionar outro ninja do release, baixe e extraia o zip e rode:

```
python3 tools/build_fighters.py <pasta_com_os_zips_extraídos> .
```

Os golpes de cada ninja ficam na tabela `FIGHTERS` do script (animação de origem, faixa de frames,
dano, knockback). Depois acrescente o id em `Game.FIGHTER_IDS`.

## Ninjas do Shinobi-Fighters-Extractor

`tools/build_from_extrator.py` converte a pasta gerada por `naruto-exportar <id>`
(`naruto_godot/<id>/`) para `assets/fighters/<fid>/`:

```
python3 tools/build_from_extrator.py /sdcard/Download/naruto_godot/90003 . \
    /sdcard/Download/sprites/personagens/90003/retratos/portrait_90003_portrait_90003_Portrait.png
```

- Cada quadro junta todas as camadas de sprite do clipe da Unity (corpo, rastro do golpe) na
  posição exata de cada uma (`offset_godot`).
- Qual clipe vira qual animação/golpe fica na tabela `FIGHTERS` do script.
- Aproximações: o quadro do acerto é estimado (no jogo original fica no logicdata cifrado) e a
  bola de fogo do Katon e o raio do Chidori são desenhados com as texturas de `efeitos/texturas`,
  porque os efeitos originais são cenas de partículas e malhas.
- Precisa de Pillow; o vídeo da ougi usa ffmpeg se estiver instalado.

## Personagens MUGEN

`tools/build_from_mugen.py` converte um personagem MUGEN (`.def`, `.sff`, `.air`, `.cns`/`.cmd`,
`.snd`) para o formato do jogo:

```
python3 tools/build_from_mugen.py <pasta_do_personagem> . abigail
```

- `tools/mugen.py` lê SFF v1/v2 (RLE8, RLE5, LZ5, PNG e paletas), AIR (quadros, tempos, Clsn1/Clsn2),
  SND (WAV) e CNS (estados e controladores).
- `tools/mugen_compose.py` simula a linha do tempo de cada golpe: animação do personagem,
  Explod e Helper (projéteis, tentáculos) compostos em cada quadro, VelSet vira o deslocamento
  do corpo, e os acertos usam as caixas **Clsn1 reais** no tick em que o HitDef está ativo.
- Brilhos com mistura aditiva viram transparência; silhuetas brancas de mistura subtrativa
  ficam escuras. Sprites pequenos são ampliados com pixels nítidos (`"pixel": true`).
- Os golpes escolhidos ficam na tabela `CHARACTERS` do script (estado do CNS, duração, dano).

## Música

Não veio trilha nos pacotes. Coloque `assets/music/battle.ogg` (e `title.ogg`) que o jogo toca em loop.

## Testes

```
godot --headless --path . res://scenes/battle.tscn -- --autotest   # CPU x CPU, imprime hits/rounds
godot --headless --path . res://tests/input_test.tscn              # simula o jogador
godot --path . res://scenes/battle.tscn -- --touch --shotdir=/tmp/s # capturas de tela
```
