# MuscleMemory

[English](README.md) · **Português**

Os costumes do Linux no Mac, para quem trocou de sistema mas não de memória muscular.

É um app de barra de menu, gratuito e open source. Cada comportamento é opinado: segue o padrão de onde você veio, sem dezenas de ajustes, e o app cuida para não brigar com o macOS. A interface segue o idioma do sistema: português ou inglês.

## Trackpad estilo libinput

O primeiro módulo deixa o trackpad do Mac com o comportamento do Linux (libinput). Ele:

1. **Ajusta o próprio macOS** pelo assistente: desliga os gestos nativos que conflitam e oferece opções úteis para quem vem do Linux. Tem "Reverter tudo".
2. **Implementa os toques no estilo libinput** lendo o trackpad direto pelo MultitouchSupport.framework:

| Gesto | Resultado |
|---|---|
| toque | clique |
| toque, toque | duplo clique (seleciona palavra) |
| toque, toque, toque | triplo clique (seleciona linha) |
| toque com 2 dedos | clique direito |
| toque com 3 dedos | clique do meio |
| toque, depois toque-e-arrasta | arrastar (mover texto selecionado, arquivos, janelas) |
| toque, toque, depois toque-e-arrasta | seleção palavra por palavra |

Tempos e limites seguem os padrões do libinput e não são configuráveis. As opções são as mesmas que o libinput/GNOME oferecem:

- **Toque com vários dedos:** 2 dedos = direito e 3 = meio (padrão), ou o inverso.
- **Tocar e arrastar:** ligado por padrão.
- **Drag lock:** desligado, com tempo (300 ms) ou fixo (só solta com um novo toque).
- **Ignorar toques enquanto digita:** 200 ms depois de uma tecla, 500 ms enquanto digita. Atalhos com ⌘, ⌃ ou ⌥ não contam.

Para não brigar com o macOS:

- Um segundo dedo durante um arrasto solta o botão na hora, então rolagem, swipes e pinça funcionam normalmente.
- Contatos que não contam como toque: o **polegar** apoiado na faixa de baixo (15% da altura) quando há outro dedo, a **palma** nas laterais (8% da largura) ou grande demais, e dedos que já estavam **parados** quando outro encostou.
- O assistente corrige os gestos do macOS que conflitam (tap-to-click, Pesquisar com 3 dedos, arrastos nativos e Smart Zoom). Se algum for religado, o menu avisa.
- Enquanto o “Tocar para clicar” do macOS continuar ativo (ele só desliga de vez ao encerrar a sessão), os cliques dele são descartados para cada toque não virar dois cliques.

## Colar com o botão do meio

Como a seleção primária do X11: selecionar texto (arrastando, com duplo ou triplo clique, Shift + setas ou ⌘A) o guarda numa seleção separada do clipboard, e o botão do meio (ou o toque com 3 dedos) cola essa seleção no campo de texto sob o cursor. Liga e desliga em Ajustes; vem ligado, como no GNOME.

- A seleção é lida pela Acessibilidade, sem ⌘C: o clipboard do macOS não é tocado ao selecionar. Apps que não informam a seleção ao macOS (como o VS Code) não alimentam a seleção primária.
- Fora de campos de texto (links, abas) o clique do meio segue normal para o app.
- Apps que já colam com o botão do meio sozinhos (iTerm2, Ghostty, kitty, Alacritty, WezTerm, XQuartz) recebem o clique sem interferência.
- Para colar, o texto é inserido pela Acessibilidade. Onde isso não funciona (Terminal, por exemplo), o app usa ⌘V e devolve o conteúdo anterior do clipboard logo em seguida, marcado como transitório para gerenciadores de clipboard.

## Calendário no relógio

Como no GNOME, KDE e Cinnamon: clicar no relógio da barra de menus desce um calendário com o mês atual, setas para trocar de mês e um botão para abrir o app Calendário. Dá para ligar e desligar nos Ajustes; vem ligado.

- O clique deixa de abrir a Central de Notificações. Para ela, use **⌥ + clique** no relógio ou deslize 2 dedos a partir da borda direita do trackpad.
- Fecha com outro clique no relógio, clique fora ou Esc.
- Não mostra eventos, então não precisa da permissão de Calendário.
- O relógio é achado pela Acessibilidade. Se uma versão do macOS não deixar o app reconhecê-lo, o clique funciona como sempre.

## Próximos passos

Ideias de outros costumes, cada um como um módulo que dá para ligar e desligar:

- direção de rolagem separada para mouse e trackpad
- Alt + arrastar para mover janelas, Alt + botão direito para redimensionar
- Home/End no início e no fim da linha
- cedilha (ç) com `'` + `c` no US Internacional
- Alt-Tab com todas as janelas e trocar as teclas modificadoras (vale olhar o [AltTab](https://github.com/lwouis/alt-tab-macos) e o Karabiner-Elements antes)

## Instalação

1. Baixe o `MuscleMemory-X.Y.Z.dmg` em [Releases](https://github.com/anmarco/musclememory/releases). É um só para Apple Silicon e Intel; pede macOS 14+.
2. Abra o DMG e arraste o MuscleMemory para a pasta Aplicativos.
3. Abra o app. Na primeira vez o macOS mostra **“O Item MuscleMemory Não Foi Aberto”** (“A Apple não pôde verificar se o item MuscleMemory está livre de algum malware…”). Isso acontece porque o app ainda não é notarizado pela Apple; o código é aberto e dá para compilar você mesmo (veja abaixo). **Não clique em “Mover para o Lixo”.** Para liberar:
   - **macOS 15 ou mais novo:** clique em **OK**, vá em Ajustes do Sistema › Privacidade e Segurança, role até o fim e, ao lado do aviso sobre o MuscleMemory, clique em **Abrir Mesmo Assim**. Confirme com a senha ou o Touch ID.
   - **macOS 14:** clique em **Cancelar**, depois clique com o botão direito no app em Aplicativos › **Abrir** › **Abrir**.

Isso só é necessário uma vez por versão baixada. A permissão de **Acessibilidade** é mantida entre atualizações a partir da 0.1.3. Quem vem da 0.1.2 ou anterior precisa remover a entrada antiga em Ajustes do Sistema › Privacidade e Segurança › Acessibilidade e adicionar de novo uma última vez.

## Build

Precisa só dos Command Line Tools. Não usa SwiftPM nem Xcode.

```sh
scripts/make-signing-cert.sh   # uma vez: certificado local para assinar o app
scripts/build.sh               # compila em build/ (use "release" para otimizar)
scripts/build.sh test          # roda os testes e confere as traduções
MM_ARCH=x86_64 scripts/build.sh release   # build para Intel
open build/MuscleMemory.app
```

Na primeira execução o assistente abre sozinho. Dê a permissão de **Acessibilidade**, clique em **Corrigir conflitos** e encerre a sessão uma vez, para o “Tocar para clicar” do macOS desligar de vez.

Para ver o que o engine decide: `/usr/bin/log stream --predicate 'subsystem == "io.github.anmarco.musclememory"'` (o caminho completo importa no zsh, onde `log` é um comando embutido). Em “Depurar toques”, cada contato aparece com a cor da classificação (dedo, polegar, apoiado, palma).

`build/mtspike` imprime os toques brutos, para diagnóstico. Com `--engine`, roda o engine no terminal.

## Contribuindo

A `main` só recebe mudanças por pull request, e o CI (build, testes e conferência das traduções) tem que passar. Para publicar um release, crie uma tag num commit da `main`:

```sh
git tag v0.2.0 && git push origin v0.2.0
```

O workflow de release roda os testes, compila o app universal (Apple Silicon e Intel) com essa versão, assina e publica o DMG e seu SHA-256 na página de Releases (`scripts/package.sh` faz o empacotamento).

A assinatura usa um certificado fixo, para o macOS manter a permissão de Acessibilidade entre versões. Ele fica nos secrets `MM_SIGNING_P12` e `MM_SIGNING_P12_PASSWORD`, criados uma vez com `scripts/make-release-cert.sh`. Com um certificado Developer ID nesses secrets e mais `MM_NOTARY_KEY` (chave `.p8` da App Store Connect API em base64), `MM_NOTARY_KEY_ID` e `MM_NOTARY_ISSUER`, o DMG também é notarizado e abre sem aviso.

## Estrutura

- `Sources/CMultitouch`: shim em C que carrega o framework privado via `dlopen`.
- `Sources/TouchEngine`: máquina de estados (`TapStateMachine`, lógica pura e testada), emissão de eventos e event tap.
- `Sources/MiddlePaste`: colar com o botão do meio (seleção primária).
- `Sources/ClockCalendar`: clique no relógio e os dias do calendário.
- `Sources/SystemSettings`: ajustes do sistema usados pelo assistente.
- `Sources/MuscleMemory`: app SwiftUI de barra de menu.
- `Resources/*.lproj`: traduções. Os textos da interface ficam em português no código e servem de chave; `scripts/check-strings.py` confere que cada um tem tradução em inglês.
- `Tests/`: casos da máquina de estados.

**Aviso:** o MultitouchSupport é privado. Um update do macOS pode quebrar a leitura dos toques; essa parte fica isolada em `MultitouchBridge.swift`.

## Licença

[GPL-3.0](LICENSE). O MultitouchSupport.framework vem com o macOS e entra na exceção de bibliotecas do sistema da GPL.
