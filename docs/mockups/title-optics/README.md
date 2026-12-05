# RINNER 시작 화면의 성운과 별

[목표 이미지·이전 버전·Ultra 비교](../title-volume-comparison.jpg) · [등장 연출 GIF](../title-volume-intro.gif) · [1080 × 1920 최종 화면](final.png)

[성운](gas.png) · [별](stars.png) · [Bloom 전](before-bloom.png) · [Bloom 후](after-bloom.png) · [확대 비교](passes.jpg)

목표 이미지의 원본 크기인 941 × 1672로 게임을 실행해 같은 영역을 비교했다. 별도 1080 × 1920 캡처에서 왼쪽 위 성운의 픽셀별 최대 RGB 값은 중앙값이 51에서 50으로, 99.9백분위가 214에서 250으로 바뀌었다. 중앙의 빈 공간은 전후 모두 중앙값 30이었다. 측정 영역은 왼쪽 위 463 × 490픽셀과 중앙 (405, 1015)에서 시작하는 265 × 95픽셀이다.

9:16 화면에 중심이 들어오는 고정 시드 별은 1,417개에서 838개로 줄었다. 남은 별은 기존 위치에 있다. 희미한 별 701개, 보통 별 111개, 밝은 별 22개와 성운에 묻힌 광원 4개로 구성한다. Bloom을 켜고 끈 배경 캡처에서는 전체 픽셀의 88.5%가 같은 RGB 값이었다.

## 렌더링

Godot 4.7.2의 GL Compatibility에서 시선당 96개 지점의 가스 발광과 먼지의 광흡수를 적분한다. 성운을 따라 놓인 가스 덩어리마다 광원이 비추는 면의 두께가 다르다. 얇은 필라멘트는 밝은 가스 사이에 연결하고, 가까운 먼지 기둥은 뒤쪽 가스의 일부를 가린다. 먼 청록색 가스는 더 큰 스케일의 구조만 드러낸다. 서로 다른 세 깊이의 적분 결과를 1080 × 1920으로 각각 저장해 게임에서 작은 시차를 주어 합성한다. [PBRT의 매질 투과율 설명](https://pbr-book.org/4ed/Volume_Scattering/Transmittance)

성운의 고휘도 부분은 전용 HDR SubViewport에서 추출한다. 세 반경의 가우시안 Bloom 중 좁은 광채에 가장 큰 가중치를 준다. 별은 화면 기본 해상도에서 가우시안 중심핵과 Moffat 광채를 합성한다. Ultra에서는 픽셀보다 작은 중심핵의 빛을 픽셀 면적으로 적분한다. 밝은 별의 바깥 광채는 중심핵 크기와 독립적인 반경과 색을 갖는다. UI는 배경의 Bloom 입력에서 제외한다. [Photutils의 Moffat 광학 프로파일](https://photutils.readthedocs.io/en/stable/api/photutils.psf.MoffatPSF.html)

**GUI Editor → 시작 화면 → 성운과 별**에서 성운 밝기, 별 밝기, 별 중심핵 크기, 밝은 별의 외부 광채 크기, 전체 광채를 각각 조절할 수 있다. Ultra는 가장 세밀한 가스 밉 레벨과 세 반경의 Bloom을 사용한다. High는 두 반경, Medium은 한 반경을 사용한다. Low는 성운 Bloom을 끄고 낮은 해상도의 가스 밉 레벨을 읽는다.

## 프레임 및 입력 측정

GeForce RTX 2060, Godot GL Compatibility, 1080 × 1920, 수직 동기화와 FPS 제한 해제, Dummy 오디오 드라이버에서 측정했다. 각 조건에서 40프레임을 예열하고 192프레임을 수집했다. 표는 세 번 실행한 결과의 중앙값이다.

| 화면 | GPU 중앙값 | GPU 95백분위 | 프레임 간격 95백분위 |
| --- | ---: | ---: | ---: |
| Ultra | 0.683 ms | 0.698 ms | 1.879 ms |
| High | 0.644 ms | 0.682 ms | 1.048 ms |
| Medium | 0.507 ms | 0.515 ms | 0.674 ms |
| Low | 0.495 ms | 0.500 ms | 0.622 ms |
| 곡 플레이 | 0.157 ms | 0.159 ms | 1.358 ms |

이전 버전에서 같은 방법으로 측정한 GPU 중앙값은 Ultra 0.534 ms, 곡 플레이 0.158 ms였다. 이번 측정에서 세 번 모두 32회의 터치 이벤트가 입력 패드에 도달했다. 주입한 이벤트부터 다음 프레임의 Godot 렌더 제출 완료 신호까지 95백분위는 1.345 ms였다. 터치 패널과 디스플레이, 오디오 출력의 물리적 지연은 별도 실측이 필요하다.

Android 에뮬레이터의 1080 × 2400 화면에서 등장 연출 완료 후의 배경과 곡 선택 후 실제 플레이 화면을 확인했다. 기기별 FPS와 터치 패널 지연은 별도 실측이 필요하다. [Android 타이틀 캡처 축소본](android-preview.jpg)

## 재현

프로젝트 루트에서 그래픽 드라이버가 있는 Godot 실행 파일로 다음 명령을 실행한다. 캡처 경로는 로컬 절대 경로로 지정한다.

```sh
godot --path . --script res://tools/title_volume/bake.gd
godot --headless --path . --import
godot --path . --fixed-fps 60 --script res://tools/title_volume/capture.gd -- /absolute/path/to/captures
godot --path . --fixed-fps 60 --script res://tools/title_volume/capture.gd -- /absolute/path/to/reference-size 941 1672
godot --path . --disable-vsync --max-fps 0 --audio-driver Dummy --script res://tools/title_volume/profile.gd
```
