# RINNER 시작 화면의 성운과 별

[목표 이미지·이전 버전·Ultra 비교](../title-volume-comparison.jpg) · [등장 연출 GIF](../title-volume-intro.gif) · [1080 × 1920 최종 화면](final.png)

[성운](gas.png) · [별](stars.png) · [Bloom 전](before-bloom.png) · [Bloom 후](after-bloom.png) · [확대 비교](passes.jpg)

## 첫 성운 셰이더 기록

처음 절차적으로 그린 성운(커밋 `766df1c`)의 게임 화면이다. 비교샷은 왼쪽이 당시 레퍼런스, 오른쪽이 시작 후 8초의 게임 화면이다.

[8초 스크린샷](first-nebula/title-at-8s.png) · [당시 비교샷](first-nebula/reference-comparison.jpg) · [원본 등장 GIF](first-nebula/reveal.gif)

## 화면 비교

목표 이미지와 같은 941 × 1672에서 수정 전후의 시작 화면을 캡처했다. 왼쪽 위 성운에는 남보라와 연분홍 발광부가, 오른쪽에는 남청색 반사광과 청록색 가스가 함께 보인다. 중앙 여백의 최대 RGB 채널 중앙값은 전후 모두 30/255였다.

별의 중심이 1080 × 1920 화면 안에 들어오는 경우를 기본 설정에서 집계했다. 총 838개에서 602개로 줄었다. 희미한 별은 701개에서 464개로 줄였고, 중간 별 109개와 밝은 별 21개를 남겼다. 별도 위치를 지정한 별은 기존 4개에 4개를 추가했다. 청록 가스가 끝나는 오른쪽 위와 왼쪽 아래의 빈 하늘에서도 각각 푸른색과 보랏빛 광채를 볼 수 있다.

941 × 1672의 별 전용 패스에서 원주 중심선 양옆 2.4 원화 픽셀 안에 빛이 남은 픽셀은 164개에서 0개로 줄었다. 320 × 568, 1080 × 2400, 1280 × 720에서도 같은 영역은 0이었다. 원주 측면과 바로 옆 하늘의 평균 명암 차이는 11.6에서 0.2로 줄었다. 위·아래 마름모 중심의 RGB 값과 로고 및 문구의 밝은 획은 전후 캡처에서 일치했다.

## 렌더링과 조절

Godot 4.7.2의 GL Compatibility에서 타이틀 원화와 배경을 합성한다. 성운은 96개 지점에서 가스의 발광·산란과 먼지의 흡수를 적분한다. 세 깊이 구간마다 총 발광량, 산란광, 광학 두께, 강한 빛을 받은 가스의 발광량을 RGBA에 저장한다. 강하게 조사된 가스와 전체 가스의 발광 비율은 같은 밝기의 가스에도 서로 다른 색을 준다. 전경 먼지의 돌출부와 그 뒤로 빛이 드는 가스층을 따로 계산해 공동과 밝은 경계의 깊이를 살렸다.

오프라인 HDR SubViewport에서 밝은 가스의 RGB를 추출하고 반경이 다른 세 개의 가우시안 필터를 적용한다. 게임에서는 이 색상 캐시와 작은 시차가 있는 세 깊이 이미지를 합성한다. 별은 화면 기본 해상도에서 가우시안 중심핵과 Moffat 광채를 그린다. 주변 가스 색은 광채에 섞이고 밝은 중심은 백색에 가깝게 남는다. 성운과 별에만 Bloom이 적용된다. [Moffat 광학 프로파일](https://photutils.readthedocs.io/en/stable/api/photutils.psf.MoffatPSF.html)

원주는 타이틀 원화에 들어 있다. 선 바로 안쪽과 바깥쪽에서 원래 하늘색을 복원하고, 각도에 따라 선의 밝기를 감쇠시킨다. 별은 각 광원의 중심과 광채 반경을 기준으로 원주에 닿을 때만 통째로 제외한다. 중앙 가스에는 원형 마스크를 적용하지 않는다.

**GUI Editor → 시작 화면 → 성운과 별**에서 품질, 성운과 별의 밝기, 별 중심핵과 외부 광채 크기, Bloom과 등장 시간을 조절할 수 있다.

## 품질과 성능

GeForce RTX 2060, Windows, GL Compatibility, 1080 × 1920에서 측정했다. 수직 동기화와 FPS 제한을 해제하고 Dummy 오디오 드라이버를 사용했다. 조건마다 40프레임 예열 후 192프레임을 수집했다. 표는 세 번 측정한 결과의 중앙값이다.

| 화면 | GPU 중앙값 | GPU 95백분위 | 프레임 간격 95백분위 |
| --- | ---: | ---: | ---: |
| Ultra | 0.919 ms | 1.899 ms | 2.078 ms |
| High | 0.644 ms | 1.502 ms | 1.569 ms |
| Medium | 0.632 ms | 1.581 ms | 1.631 ms |
| Low | 0.612 ms | 1.556 ms | 1.564 ms |
| 곡 플레이 | 0.159 ms | 0.163 ms | 2.132 ms |

게임 중 주입한 터치 32회가 세 번 모두 입력 패드에 도달했다. 이벤트 주입부터 다음 렌더 제출 완료 신호까지 95백분위는 2.128 ms였다. 물리적 터치·오디오 지연은 별도 측정 대상이다.

1. **Ultra**로 세 반경의 광채, 가장 세밀한 가스 이미지와 서브픽셀 별 적분을 사용한다.
2. **High**로 가장 넓은 Bloom을 줄이는 것이 첫 절충점이다. 같은 순간의 1080 × 1920 화면에서 Ultra 대비 채널당 평균 절대 차이는 0.27/255였다. 별은 같은 출력 해상도를 사용한다.
3. **Medium**은 좁은 반경의 Bloom만, **Low**는 성운 Bloom 없이 더 거친 가스 밉 레벨을 사용한다. 저장된 96단계 적분과 세 깊이 레이어는 공유한다.
4. 이후 실제 대상 기기에서 GPU 시간이 부족하면 성운 합성만 절반 해상도의 배경 버퍼로 옮기는 순서가 적절하다. 별과 원주, 텍스트는 화면 해상도를 유지한다. 베이크 단계의 샘플 수는 주로 에셋 제작 시간에 영향을 준다. [Godot GPU 최적화 안내](https://docs.godotengine.org/en/stable/tutorials/performance/gpu_optimization.html)

Windows 실행 화면 외에 1080 × 2400 Android 에뮬레이터에서 최종 APK의 타이틀도 확인했다. 위 시간 측정은 Windows에서 수행했다. [Android 타이틀 캡처](android-preview.jpg)

## 재현

프로젝트 루트에서 그래픽 드라이버가 있는 Godot 실행 파일로 다음 명령을 실행한다. 캡처 경로는 로컬 절대 경로로 지정한다.

```sh
godot --path . --script res://tools/title_volume/bake.gd
godot --headless --path . --import
godot --path . --fixed-fps 60 --script res://tools/title_volume/capture.gd -- /absolute/path/to/captures
godot --path . --fixed-fps 60 --script res://tools/title_volume/capture.gd -- /absolute/path/to/reference-size 941 1672
godot --path . --disable-vsync --max-fps 0 --audio-driver Dummy --script res://tools/title_volume/profile.gd
```
