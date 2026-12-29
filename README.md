# Atualizador RadCom

App Android que recebe um `firmware.bin` pelo WhatsApp e grava no equipamento
pelo Wi-Fi dele, usando a atualização (`/ota/update`) que o firmware já tem.

## Como usar

1. **No WhatsApp,** segure o arquivo `.bin`, toque em **Compartilhar** e escolha
   **Atualizador RadCom**. Também dá para usar **Selecionar arquivo** no app.
   O arquivo fica guardado: depois disso não precisa de internet.
2. **Ligue o Wi-Fi do equipamento** e toque em **Buscar**. A rede que combina com
   o firmware aparece em destaque. Toque em **Conectar**.
3. Confira a versão atual e a nova e toque em **Atualizar dispositivo**.
4. Se aparecer **Falta confirmar**, ligue de novo o Wi-Fi do equipamento e toque
   em **Confirmar**. Alguns equipamentos reiniciam com o Wi-Fi desligado.

Na primeira vez com cada tipo de equipamento, o app pede a senha do Wi-Fi e o
login de atualização, e guarda no armazenamento seguro do celular.

Requisitos: Android 10 ou mais novo para conectar automaticamente. Do Android 7
ao 9, a conexão é feita pelas configurações do sistema.

## O que o app confere no arquivo

- É um firmware de ESP32 e chegou inteiro (SHA-256 gravado no fim do arquivo).
- Tem a rota `/ota/update`. Sem ela, o equipamento perderia a atualização por
  Wi-Fi. No código, é preciso chamar `web.WEB_OTA(true)`.
- Em que rede ele serve: o nome da rede criada pelo firmware está no `.bin`.
- A versão, quando ela aparece de forma clara, como `v0.0.2`.

Limites: equipamentos diferentes com o mesmo começo de rede (como `CANHAO-1` e
`CANHAO-2` de modelos diferentes) não são distinguidos. O app também não prova
quem criou o arquivo; isso exigiria assinar o firmware e conferir na ESP.

## Gerar o APK

```powershell
flutter build apk --release
```

O arquivo sai em `build/app/outputs/flutter-apk/app-release.apk`. Se aparecer
`Unable to establish loopback connection`, rode antes no mesmo terminal:

```powershell
$env:JAVA_TOOL_OPTIONS = "-Djdk.net.unixdomain.tmpdir=C:/Users/Public"
```

Para o APK sugerir as senhas, copie `config.example.json` para
`config.local.json`, preencha e acrescente
`--dart-define-from-file=config.local.json`. Quem tiver o APK poderá extraí-las.

## Testes

```powershell
flutter analyze
flutter test
```

Para usar o app com uma ESP falsa, no emulador (usuário `teste`, senha
`teste123`):

```powershell
dart run tool/simulador_esp.dart normal 8080
flutter run --dart-define=ESP_URL=http://10.0.2.2:8080
```

Modos: `normal`, `semEspaco`, `quedaNoEnvio`, `semResposta`, `naoVolta` e
`versaoAntiga`.
