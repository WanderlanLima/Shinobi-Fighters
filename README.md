# Shinobi Fighters

Jogo de luta 2D de plataforma para Android, feito em **Godot 4.4** (renderizador Compatibility).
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

- **Lutadores**: Kakashi Hatake [Anbu] e Sasuke Uchiha, com animações recortadas das exportações originais.
- **Ataques básicos**: Soco ×3 em cadeia (l1 → l2 → l3, o último lança o oponente), Forte
  (lançador / anti-aéreo) e ataque aéreo.
- **Especial** (custa 1 barra de chakra): Arte da Espada: Estocada / Katon: Gōkakyū no Jutsu.
- **Ultimate** (custa 3 barras, não pode ser defendida): Estilo Relâmpago: Espada Relâmpago Dupla / Kirin,
  com o vídeo de cut-in do jogo original (convertido para .ogv), a arte em close, a tela escurecida e
  invencibilidade durante o golpe.
- **Ponto de impacto**: cada `hitEvent` do Spine vira um hit no frame certo; a hitbox é calculada a
  partir dos pixels do próprio frame (a parte à frente do corpo), e o impacto aparece onde a hitbox
  encosta na hurtbox do oponente.
- **Sensação de impacto**: hitstop, tremor de câmera, faíscas e anéis de choque (partículas),
  corte diagonal, flash branco no atingido, contador de HITS, slow-motion no K.O.
- **Sistema de luta**: defesa (botão ou segurar para trás), dano reduzido ao defender especiais, juggle
  com limite, escala de dano em combos, cancelamento de golpes em especial/ultimate (estilo KOF),
  corrida com toque duplo, recuo (backstep), knockdown e levantada com invencibilidade, carregar chakra
  com a aura global de charge exportada.
- **Plataforma**: arena larga com três plataformas que se atravessam por baixo, pulo duplo,
  descer da plataforma com Baixo + Pulo, câmera que se afasta e acompanha os dois lutadores.
- **Partida**: melhor de 3 rounds, timer de 99 s, CPU com 3 dificuldades, modo Treino (chakra
  infinito e boneco que se recupera).
- **Controle de tela** multitoque: joystick flutuante + 7 botões (Soco, Forte, Pulo, Defesa,
  Especial, Ultimate com anel de carga, Chakra). Também funciona com teclado e gamepad.

## Controles no PC

| Ação | Tecla |
|---|---|
| Andar | A / D (ou setas) |
| Pular (pulo duplo no ar) | W ou Espaço |
| Correr / recuar | toque duplo para frente / para trás |
| Descer da plataforma | S + Pulo |
| Soco (×3 = combo) | J |
| Forte | K |
| Especial | L |
| Ultimate | I |
| Defesa | U (ou segurar para trás) |
| Carregar chakra | O (segurar) |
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

## Música

Não veio trilha nos pacotes. Coloque `assets/music/battle.ogg` (e `title.ogg`) que o jogo toca em loop.

## Testes

```
godot --headless --path . res://scenes/battle.tscn -- --autotest   # CPU x CPU, imprime hits/rounds
godot --headless --path . res://tests/input_test.tscn              # simula o jogador
godot --path . res://scenes/battle.tscn -- --touch --shotdir=/tmp/s # capturas de tela
```
