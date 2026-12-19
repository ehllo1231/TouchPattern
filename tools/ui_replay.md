# UI 입력 재생과 재검증

게임과 GUI 에디터를 평소처럼 조작할 때 쓴 입력을 저장해 다음 빌드에서 다시 실행한다. 고정된 장면 한 장만 필요하면 [기존 캡처 도구](capture_preview.gd)를 사용한다.

## 빠르게 실행하기

프로젝트 루트의 PowerShell에서 실행한다. 최초 실행 전에는 프로젝트 리소스가 임포트되어 있어야 한다. 포터블 엔진이 없으면 `start-game.cmd`로 한 번 실행한다.

```powershell
$godot = '.\.tools\Godot_v4.7.2-stable_win64_console.exe'
$ui = @('--path', '.', '--audio-driver', 'Dummy', '--script', 'res://tools/ui_replay.gd', '--')
& $godot @ui first 'key Enter; wait 0.6; shot songs'
```

실제 화면을 그리므로 `--headless`는 사용할 수 없다. `Dummy`는 스피커 출력을 끈다. 출력 장치로 직접 들을 때는 `--audio-driver`와 `Dummy`를 뺀다.

결과 경로는 콘솔의 `UI replay` 줄에 나온다. 실행할 때마다 `.tools/diagnostics/ui/실행이름/시각-프로세스번호/`를 새로 만든다. PNG, WAV 외에 다음 두 파일을 남긴다.

- `steps.txt`에 실제 사용한 명령을 한 줄씩 저장한다. 필요한 조작만 추려 별도 파일로 저장해도 된다.
- `run.json`에 시작 옵션, 시험 설정 경로, 입력 시각과 실제 캡처 시각(ms)·크기·파일명, 오류를 남긴다. 종료 코드 0은 입력 재생과 파일 저장 성공을 뜻한다. 화면 판정은 캡처를 열어 확인한다.

## 같은 조작 다시 하기

```powershell
$steps = Get-ChildItem '.tools/diagnostics/ui/first/*/steps.txt' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
& $godot @ui after "@$($steps.FullName)"
```

입력 파일에는 조작만 들어 있다. 전후 비교할 때는 `run.json`의 시작 옵션도 동일하게 지정한다. 에디터에서 저장한 값을 확인할 때만 같은 `--profile`을 지정해 차례로 실행한다. 그 외에는 기본으로 매번 깨끗한 시험 설정에서 시작한다. 여러 검토자가 동시에 실행할 때는 별도 이름을 쓴다.

## 실행 옵션

| 옵션 | 동작 |
|---|---|
| `--gui-editor` | GUI 에디터에서 시작한다. |
| `--profile 이름` | 지정한 시험 설정에서 마지막 선곡·예시 기록·설정·에디터 저장값을 이어 쓴다. |
| `--select "res://Songs/…json"` | 지정한 채보가 선택된 상태로 시작한다. 타이틀에서 Enter로 진입한다. |
| `--seed fc "res://Songs/…json"` | 해당 채보에 예시 기록을 넣는다. `fc`, `ap`, `clear` 중 하나를 고른다. 채보별로 반복 지정할 수 있다. |

시험 설정은 `.tools/diagnostics/ui/profiles/` 아래에 저장한다. GUI 레이아웃은 프로젝트 설정을 처음 한 번 복사한다. 테스트 중에는 게임의 최고 기록 저장이 꺼지므로 완주 후 개인 기록 갱신을 검증하는 용도로는 사용할 수 없다.

## 입력 명령

세미콜론 또는 줄바꿈으로 구분한다. 실행·프로필·캡처 이름은 영문 또는 밑줄로 시작하고 뒤에 영숫자, 밑줄, 하이픈을 쓸 수 있다. 한 실행 안의 캡처 이름은 각각 다르게 쓴다.

| 입력 예시 | 동작 |
|---|---|
| `size 390 844; wait 0.5` | 창 크기를 바꾸고 0.5초 기다린다. 좌표는 실제 창의 왼쪽 위 기준 픽셀이다. |
| `key Enter; keydown Right; wait 0.2; keyup Right` | 키를 한 번 누르거나 누른 상태를 유지한다. |
| `chord ctrl S` | ctrl, shift, alt 중 하나와 키를 함께 누른다. |
| `click 180 710; wheel 180 710 -1` | 왼쪽 클릭, 휠 아래 한 칸. 양수는 위로 이동한다. |
| `down 200 710; move 200 650; up 200 650` | 마우스로 누르고 이동한 뒤 놓는다. |
| `tap 470 705; touch 200 710; drag 200 645; release 200 645` | 터치 탭과 드래그. 각 좌표 뒤에 선택적으로 손가락 번호를 붙인다. |
| `shot before` | 다음 렌더링 직후 PNG 한 장을 남긴다. |
| `frames turn 0.8 12; key Right` | 0.8초 동안 초당 최대 약 12장을 촬영하며 바로 다음 명령을 실행한다. 마지막 촬영이 끝나면 종료한다. |
| `record; wait 1.5; save sample` | 게임의 최종 출력 믹스를 WAV로 저장한다. |

연속 촬영은 한 번에 한 구간씩 수행한다. 전환 전후만 짧게 지정하고, 실제 간격은 파일명과 `run.json`에서 확인한다. PNG 인코딩은 입력이 끝난 뒤에 한다. 한 실행에서 압축 전 화면 데이터가 128MiB를 넘으면 오류를 내므로 고해상도에서는 촬영 간격이나 구간을 조절한다.
