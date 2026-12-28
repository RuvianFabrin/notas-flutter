<div align="center">

<img src="linux/packaging/notas.svg" width="112" alt="Ícone do Notas">

# Notas

**Bloco de notas para Android e Linux, com sincronização direta entre o celular e o PC.**

Sem conta e sem servidor na internet: suas notas passam de um aparelho ao outro pela rede da sua casa.

![Flutter](https://img.shields.io/badge/Flutter-3.44-02569B?logo=flutter&logoColor=white)
![Android](https://img.shields.io/badge/Android-3DDC84?logo=android&logoColor=white)
![Linux](https://img.shields.io/badge/Linux-FCC624?logo=linux&logoColor=black)

<table>
  <tr>
    <td><img src="docs/lista-claro.png" width="250" alt="Lista de notas no tema claro"></td>
    <td><img src="docs/nota.png" width="250" alt="Nota aberta no editor, com itens para marcar"></td>
    <td><img src="docs/lista-escuro.png" width="250" alt="Lista de notas no tema escuro"></td>
  </tr>
  <tr>
    <td align="center">Lista</td>
    <td align="center">Editor</td>
    <td align="center">Tema escuro</td>
  </tr>
</table>

</div>

## ✨ O que ele faz

### 📝 Escrever
- **Texto formatado:** negrito, itálico, sublinhado, cores, fontes, tamanhos, citações e código.
- **Listas:** com marcadores, numeradas ou com caixas para marcar.
- **Imagens:** da galeria ou da câmera, no meio do texto.
- **Salvamento automático:** inclusive ao voltar ou fechar a janela.

### 🗂️ Organizar
- **Busca** no conteúdo das notas, sem se importar com acentos ou maiúsculas.
- **Notas fixadas** no topo e **cores** de destaque.
- **Ordenação** por título ou por data.
- **Senha** para abrir as notas que você escolher.
- **Lixeira** para restaurar o que foi excluído ou apagar de vez.
- **Tema** claro, escuro ou igual ao do sistema.

### 🔄 Sincronizar celular e PC
- **Encontra o PC pelo nome** na rede. Se preferir, conecte por QR Code.
- **Só entra quem você permitir:** o PC mostra o pedido, e você confere o número antes de aceitar.
- **Sincroniza sozinho** ao abrir, ao salvar e de tempos em tempos, ou quando você mandar.
- **Não perde edições:** se a mesma nota mudar nos dois aparelhos, ele guarda as duas versões.

### ☁️ Fazer backup
- **OneDrive**, para recuperar tudo se o aparelho for formatado.
- **Automático no Android**, mesmo com o app fechado.
- **Conferido antes de restaurar:** um backup com defeito não substitui as suas notas.

> [!NOTE]
> O backup no OneDrive ainda está em fase de testes e exige cadastrar o app no Azure.

## 🚀 Instalar

O projeto usa o [mise](https://mise.jdx.dev) para baixar as versões certas do Flutter e do Java.

```bash
git clone https://github.com/RuvianFabrin/notas-flutter.git
cd notas-flutter
mise trust && mise install
mise run deps
```

**No Linux**, este comando gera o app, instala na sua pasta de usuário e cria os atalhos no menu e na área de trabalho:

```bash
mise run instalar-pc
```

**No Android**, ajuste em `mise.toml` o caminho do SDK do Android e gere o APK:

```bash
mise run apk
```

Para instalar no celular, o APK precisa ser assinado com a sua própria chave. Crie o arquivo `android/key.properties`, que fica fora do git:

```properties
storeFile=/caminho/da/sua/chave.jks
storePassword=...
keyAlias=...
keyPassword=...
```

## 📱 Conectar o celular ao PC

1. No PC, abra **⋮ → Status da Sincronização → Iniciar Servidor**.
2. No celular, abra **⋮ → Status da Sincronização → Conectar ao PC** e escolha o computador.
3. Confira se o número é o mesmo nos dois e clique em **Permitir** no PC.

Depois da primeira vez, eles se conectam sozinhos quando o app estiver aberto nos dois, na mesma rede.

## 🔒 Privacidade

- As notas ficam guardadas nos seus aparelhos. Elas só vão para a internet se você ligar o backup no OneDrive.
- A sincronização exige permissão, mas **o tráfego na rede local não é criptografado**. Use em redes de confiança.
- A senha de uma nota impede que ela seja aberta no app, mas **não criptografa o conteúdo**, e a primeira linha continua visível na lista.

## 🛠️ Desenvolvimento

| Comando | O que faz |
|---|---|
| `mise run pc` | Abre no Linux, com hot reload |
| `mise run dev` | Abre no aparelho conectado, com hot reload |
| `mise run test` | Roda os testes |
| `mise run test-pc` | Testa o app inteiro no PC, com dados temporários |
| `mise run analyze` | Analisa o código |

**Feito com:** [Flutter](https://flutter.dev), [flutter_quill](https://pub.dev/packages/flutter_quill) no editor, SQLite para guardar as notas e [shelf](https://pub.dev/packages/shelf) no servidor de sincronização.
