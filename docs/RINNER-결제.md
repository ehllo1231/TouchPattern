# RINNER Lite와 Google Play 결제

## 무료곡 바꾸기

[lite_songs.json](../assets/charts/lite_songs.json)에서 `Songs/` 아래 **곡 폴더 이름 6개**만 편집합니다. 띄어쓰기와 대소문자까지 맞춰 주세요. 한 곡의 모든 난이도가 함께 열립니다. 안드로이드 빌드는 중복되거나 채보가 없는 폴더를 만나면 중단됩니다. PC에서는 게임을 다시 실행하고, 모바일은 새로 빌드합니다.

목록에 없는 새 정규곡은 정식판에 자동으로 포함됩니다. Lite도 선곡 화면에서 모든 곡을 미리 들을 수 있습니다. 자물쇠가 붙은 곡을 가운데로 옮겨 한 번 더 누르면 업그레이드와 구매 복원이 열립니다. 뮤직팩과 구독 상품은 아직 구현하지 않았습니다. 별도 판매할 곡을 지금 `Songs/`에 넣으면 정규곡으로 취급됩니다.

## 빌드 선택

| 목적 | Windows 실행 | 결과 |
| --- | --- | --- |
| PC 모의 구매 | `start-game.cmd` | 종료 시 Lite로 초기화 |
| 휴대폰 모의 구매 | `build-android.cmd -Preview` | `builds/android/RINNER-preview.apk` · RINNER Test · `com.rinner.game.preview` |
| Play 내부 테스트 | `build-play.cmd` | `builds/android/RINNER-play.aab` · RINNER · `com.rinner.game` |

모의 구매에서만 1,000원 예시를 표시합니다. 테스트 APK는 앱 프로세스를 종료하면 구매가 초기화됩니다. 기존 `build-android.cmd`의 디버그 APK도 모의 구매지만 정식판과 패키지명이 같아 서명 충돌이 생길 수 있습니다. 기존 앱을 제거하면 기기 기록이 삭제될 수 있으므로 테스트에는 별도 패키지인 Preview를 권합니다.

## 첫 업로드와 결제 시험

1. Play Console에서 게임을 무료 앱으로 만들고 **내부 테스트**의 새 버전에 `RINNER-play.aab`를 올립니다. 패키지명은 `com.rinner.game`입니다. [Play 앱 서명](https://developer.android.com/studio/publish/app-signing?hl=ko)에서 Google이 앱 서명 키를 관리하도록 설정합니다. 로컬 키는 업로드에 사용합니다.
2. **Google Play를 통한 수익 창출 → 제품 → 일회성 제품**에서 [일회성 제품](https://support.google.com/googleplay/android-developer/answer/16430488?hl=ko)을 만듭니다. 제품 ID는 정확히 `rinner_full`, 이름은 `RINNER 정식판`, 설명 예시는 “정규곡 전 난이도와 앞으로 추가될 정규곡을 영구 이용합니다. 뮤직팩은 별도 판매합니다.”입니다.
3. **구매** 옵션 하나를 만들고 옵션 ID는 예를 들어 `permanent`로 지정합니다. 한국 기본 가격을 **1,000원**으로 설정하고 옵션을 활성화합니다. 대여나 별도의 할인 혜택을 선택하지 마세요. 앱은 Play가 반환한 기본 구매 옵션의 현지 가격을 표시합니다. 이후 가격을 바꿀 때도 같은 제품 ID를 유지합니다.
4. 내부 테스트 대상에 시험 계정을 넣고 해당 계정의 [라이선스 테스트 설정](https://support.google.com/googleplay/android-developer/answer/6062777?hl=ko)도 확인합니다. 내부 테스트 버전을 배포하고 그 계정으로 참여 링크를 열어 Google Play에서 설치합니다. **내부 테스트만으로는 실제 청구될 수 있습니다.** [테스트 결제 수단](https://developer.android.com/google/play/billing/test/setup?hl=ko)이 표시될 때만 진행합니다.
5. 무료 6곡과 잠금 5곡, 가격, 취소, 승인 대기, 승인 후 잠금 해제, 재실행과 같은 계정의 구매 복원을 확인합니다. 환불 및 권한 취소 후에는 앱 복귀 시 잠금이 돌아오는지 확인합니다. 구매 복원은 정식판 이용 권한에 적용되며 플레이 기록을 기기 간 동기화하지 않습니다.

## 업로드 키 보관과 다음 버전

첫 업로드 키는 이미 생성했습니다. `%LOCALAPPDATA%\RINNER\signing\`의 `rinner-upload.p12`와 `upload.dpapi`를 유지하세요. 비밀번호는 현재 Windows 사용자 프로필에 묶여 있어 두 파일만 복사하면 다른 PC에서 열리지 않을 수 있습니다. 개인 키, 비밀번호, 백업은 공유하거나 저장소에 넣지 마세요.

**Windows 재설치나 PC 교체 전에** 안전한 외부 저장소에 백업하세요. 아래 경로는 예시입니다. 이미 존재하는 폴더에서 새 파일명을 정하고, 실행 후 백업용 암호를 직접 두 번 입력해 별도로 보관합니다.

```bat
build-play.cmd -BackupPath "E:\RINNER-backup.p12"
```

다음 업로드부터 [export_presets.cfg](../export_presets.cfg)의 `[preset.2.options]`에서 `version/code`를 현재 1보다 높여 매번 새 번호를 사용합니다. `build-play.cmd`는 기존 키로 서명하고 검증합니다. Godot의 Android Play 프리셋만 직접 실행한 `RINNER-unsigned.aab`는 서명 전 파일입니다. Gradle 빌드에는 JDK 17 또는 21이 필요합니다.

## 확인 범위

[GodotGooglePlayBilling 3.3.0](https://github.com/godot-sdk-integrations/godot-google-play-billing/releases/tag/3.3.0)을 사용합니다. 실행·복귀·복원 시 Play의 구매 내역을 조회합니다. 패키지, 제품 ID, 토큰과 구매 완료 상태를 확인하고 구매를 승인 처리합니다. 비소비성으로 유지하며 결제 대기 중에는 열지 않습니다. 연결 실패만으로 현재 실행 중의 정식판 권한을 지우지 않습니다. 새로 실행했을 때 Play 조회가 불가능하면 기존 구매자도 확인될 때까지 Lite로 보일 수 있습니다.

현재는 기기에서 확인하며 별도 서버 검증은 없습니다. 공개 출시 전 [Google Play 구매 검증 권장사항](https://developer.android.com/google/play/billing/security?hl=ko)에 따라 서버에서 구매 토큰을 확인하는 방식을 권장합니다. 로컬 모의 구매와 에뮬레이터만으로는 실제 계정의 가격·승인·환불·복원까지 검증할 수 없습니다.
