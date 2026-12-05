# RINNER 시작 화면의 성운과 별

[목표 이미지·이전 버전·Ultra 비교](../title-volume-comparison.jpg) · [등장 연출 GIF](../title-volume-intro.gif) · [1080 × 1920 최종 화면](final.png)

[성운](gas.png) · [별](stars.png) · [Bloom 전](before-bloom.png) · [Bloom 후](after-bloom.png) · [확대 비교](passes.jpg)

같은 시점의 Bloom 전후 캡처에서 전체 픽셀의 87.0%는 RGB 값이 일치했다. 가장 밝은 경계와 드문 별의 광채가 바뀌는 위치는 확대 비교에서 확인할 수 있다.

## 렌더링

Godot 4.7.2의 GL Compatibility에서 배경을 렌더링한다. 시선당 96개 지점에서 3D fBm 가스 밀도와 방향성 있는 리지드 노이즈를 평가한다. 광원 쪽의 밀도를 추가로 샘플링해 가스 자체의 그림자를 계산하고, 관측자 쪽부터 Beer–Lambert 투과율로 가스의 발광과 산란을 적분한다. 세 깊이 구간의 결과를 각각 1080 × 1920으로 저장한다. 게임에서는 세 구간을 조금씩 다른 속도로 이동시키며 다시 합성한다. [PBRT의 매질 투과율 설명](https://pbr-book.org/4ed/Volume_Scattering/Transmittance)

Bloom은 배경의 선형 HDR 광량에서 밝은 부분을 추출하고, 전용 SubViewport에서 세 반경의 분리형 가우시안 필터를 적용해 미리 계산한다. 별은 화면 해상도에서 고정 시드로 그린다. 가우시안 중심핵과 Moffat 광채를 사용하며, 드물게 밝은 별에 짧은 회절광을 더한다. 마지막 합성 단계에서 기존 타이틀 원화를 그린다.

**GUI Editor → 시작 화면 → 성운과 별**에서 품질과 광채를 조절할 수 있다. 모든 품질은 같은 96단계 적분 결과를 공유한다. Ultra는 가장 세밀한 가스 밉 레벨, 세 반경의 Bloom과 서브픽셀 별 중심핵의 픽셀 면적 적분을 사용한다. High는 두 반경, Medium은 한 반경을 사용한다. Low에서는 성운 Bloom을 끄고 낮은 해상도의 가스 밉 레벨을 읽는다.

## 프레임 및 입력 측정

GeForce RTX 2060, Godot GL Compatibility, 1080 × 1920, 수직 동기화와 FPS 제한 해제, Dummy 오디오 드라이버에서 측정했다. 각 조건에서 40프레임을 예열하고 192프레임을 수집했다. 표는 세 번 실행한 결과의 중앙값이다.

| 화면 | GPU 중앙값 | GPU 95백분위 | 프레임 간격 95백분위 |
| --- | ---: | ---: | ---: |
| Ultra | 0.534 ms | 1.201 ms | 1.381 ms |
| High | 0.489 ms | 0.948 ms | 1.037 ms |
| Medium | 0.484 ms | 0.933 ms | 1.006 ms |
| Low | 0.475 ms | 0.928 ms | 1.048 ms |
| 곡 플레이 | 0.158 ms | 0.161 ms | 2.538 ms |

수정 전 같은 환경에서 한 차례 측정한 시작 화면 GPU 중앙값은 0.851 ms, 플레이 GPU 중앙값은 0.158 ms였다. 차트 재생 중 매번 32회의 터치 이벤트를 주입했고, 세 번 모두 32회가 입력 패드에 도달했다. 이벤트 주입부터 다음 프레임의 Godot 렌더 제출 완료 신호까지 95백분위는 2.501 ms였다. 수정 전 단일 실행에서는 2.249 ms였다. 터치 패널, 디스플레이 스캔아웃, 오디오 출력 지연은 이 수치의 측정 범위 밖이다.

Android 에뮬레이터의 1080 × 2400 화면에서 등장 연출 완료 후의 배경과 곡 선택 후 실제 플레이 화면을 확인했다. 기기별 FPS와 터치 패널 지연은 별도 실측이 필요하다. [Android 타이틀 캡처 축소본](android-preview.jpg)

## 재현

프로젝트 루트에서 그래픽 드라이버가 있는 Godot 실행 파일로 다음 명령을 실행한다. 캡처 경로는 로컬 절대 경로로 지정한다.

```sh
godot --path . --script res://tools/title_volume/bake.gd
godot --headless --path . --import
godot --path . --fixed-fps 60 --script res://tools/title_volume/capture.gd -- /absolute/path/to/captures
godot --path . --disable-vsync --max-fps 0 --audio-driver Dummy --script res://tools/title_volume/profile.gd
```
