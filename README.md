<img src="icone/icone.png" width="128" alt="Ícone do Ar no Mac">

# Ar no Mac

Controle o ar-condicionado **Gree** ou **LG** pela barra de menus do Mac.

## O que precisa

- macOS 14 ou mais novo (Intel ou Apple Silicon)
- O ar já conectado ao Wi-Fi pelo app da marca (Gree+ ou LG ThinQ)
- **Gree:** o Mac no mesmo Wi-Fi do ar
- **LG:** internet e a conta usada no app LG ThinQ

## Instalar

1. Baixe `Ar-no-Mac.zip` em [Releases](https://github.com/andreyknabbenn/ar-no-mac/releases/latest) e abra o arquivo.
2. Arraste **Ar no Mac** para a pasta Aplicativos e abra.
3. Na primeira vez, o macOS bloqueia o app, porque ele não tem a assinatura paga da Apple. Se você confia nele, vá em **Ajustes do Sistema > Privacidade e Segurança**, role até o fim e clique em **Abrir Mesmo Assim**.

O ícone aparece na barra de menus, no alto da tela. O app não aparece no Dock.

Se preferir compilar, instale as ferramentas da Apple (`xcode-select --install`) e rode `./instalar.sh` na pasta do projeto.

## Primeira configuração

**Gree:** escolha Gree e permita o acesso à rede local. O app encontra o ar sozinho.

**LG:** o app pede um código de acesso pessoal, criado no site oficial da LG:

1. Entre em [connect-pat.lgthinq.com](https://connect-pat.lgthinq.com) com a mesma conta do app ThinQ.
2. Clique em **Add new token**, dê um nome, marque todas as permissões e crie.
3. Copie o código, cole no app, confira o país e clique em **Conectar**.

O código funciona como uma senha: não mande para ninguém. Ele fica nas Chaves do Mac e só é enviado para a LG. Para sair da conta, clique em **Trocar ar**. Depois de atualizar o app, o macOS pode pedir a senha do Mac para liberar as Chaves.

## Bom saber

- O suporte ao LG segue a [API oficial](https://github.com/thinq-connect/pythinqconnect), mas até agora só foi testado com um servidor simulado.
- No LG, mudanças feitas pelo controle remoto podem levar até 1 minuto para aparecer com o painel aberto. A LG limita a quantidade de consultas.
- O app mostra só os modos, velocidades e funções que o modelo LG informa ter.
- As chaves fixas no código são públicas, iguais para todo mundo: a do [SDK da LG](https://github.com/thinq-connect/pythinqconnect/blob/main/thinqconnect/const.py) e as duas do protocolo local do Gree. Nenhuma dá acesso à conta de alguém.
- Projeto pessoal, sem ligação com a Gree ou a LG.

## Para desenvolver

- `swift run ArGree estado`: mostra o que o ar Gree responde
- `swift run ArGree teste <pasta>`: testa o painel sem rede e salva imagens
- `python3 testes/lg_simulado.py` e, em outro terminal, `LG_URL=http://127.0.0.1:8791 swift run ArGree teste-lg <pasta>`: testa a primeira configuração do LG

## Licença

MIT
