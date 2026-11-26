# Clear Flicker — Final Cut Pro용 독립 플리커 보정

공식 FxPlug SDK 4.3.6으로 빌드한 로컬 개발판입니다. 이 Mac에서 효과 등록, 8개 조절 항목, 미리보기, 960×270/30fps/60프레임 파일 내보내기를 확인했습니다. 소스 폴더는 `~/git/flicker_free_final_cut`입니다.

자체 워터마크를 넣지 않는 독립 구현입니다. Digital Anarchy Flicker Free와 동일한 알고리즘·결과·성능을 보장하지 않으며, 기존 플러그인이나 영상의 워터마크를 제거하지 않습니다.

## 사용 및 설치

현재 이 Mac에는 앱과 사용자용 효과 템플릿을 설치해 두었습니다. Final Cut Pro의 효과 브라우저에서 **Clear Flicker → Clear Flicker**를 클립에 적용하세요. 기존 Flicker Free와 별개의 효과입니다.

재설치 또는 시스템 전체 설치는 `dist/ClearFlicker-0.1.0.pkg`를 더블클릭한 뒤 macOS 설치 안내를 따릅니다. Final Cut Pro를 종료한 상태에서 설치하고 다시 실행하세요. 이 패키지는 로컬 개발용 ad-hoc 서명이며 Developer ID 서명·공증은 없습니다.

시스템 설치 위치:

```text
/Applications/Clear Flicker/Clear Flicker.app
  Contents/PlugIns/ClearFlicker.pluginkit
/Library/Application Support/Final Cut Pro/Templates.localized/
  Effects.localized/Clear Flicker/Clear Flicker/
```

현재 검증에 사용한 사용자 템플릿은 `~/Movies/Motion Templates.localized/Effects.localized/Clear Flicker/Clear Flicker/`에 있습니다. `.pkg`로 시스템 설치하기 전 이 프로젝트에서 만든 사용자 템플릿을 백업 위치로 이동하면 중복 표시를 피할 수 있습니다:

```sh
cd ~/git/flicker_free_final_cut
./scripts/prepare_system_install.sh
```

이 스크립트는 프로젝트와 동일한 Clear Flicker 템플릿만 이동하며 앱이나 다른 효과에는 손대지 않습니다. 이후 `.pkg`를 설치해야 효과가 다시 표시됩니다. 이미 설치된 현재 사용자용 효과를 그대로 사용할 때는 실행할 필요가 없습니다.

## 시작 설정

- Strength: 1, Time Radius: 4, Step: 1, Rolling Bands: 0부터 비교합니다.
- 보정이 거의 없으면 Motion Sensitivity를 조금씩 높여 주변 프레임의 밝기 차이를 더 허용합니다.
- Scene Cut Threshold를 높이면 더 많은 프레임을 받아들이지만 실제 장면 전환에서도 보정이 이어질 수 있습니다.
- 가로 밴드에는 Rolling Bands를 올려 보고, Band Smoothing으로 행별 계수를 부드럽게 합니다.
- 강도를 낮추려면 Strength를 줄입니다. Radius/Step을 크게 하면 메모리와 처리 시간이 늘어납니다.

주변 프레임의 밝기 비율로 현재 프레임의 노출을 보정합니다. 인접 영상 자체를 섞거나 광학 흐름으로 정렬하지 않습니다. 큰 움직임, 국소·색상 플리커, 클리핑에는 한계가 있고 의도적인 노출 변화도 완화할 수 있습니다. CPU 구현이라 실시간 재생을 보장하지 않습니다. 변환 버퍼 제한은 렌더당 2 GiB이며 호스트 버퍼는 별도입니다.

## 빌드 및 검증

```sh
cd ~/git/flicker_free_final_cut
./scripts/test.sh
./scripts/test_adapter.sh
./scripts/build_plugin.sh
./scripts/package.sh
```

사용자가 제공한 `~/Downloads/FxPlug_SDK_4.3.6.dmg`를 읽기 전용으로 열고 공식 SDK를 `vendor-downloads/fxplug-4.3.6`에 추출했습니다. 스크립트가 이 위치를 자동 인식합니다. 다른 환경에서는 공식 SDK를 설치하거나 아래 경로를 지정합니다:

```sh
FXPLUG_SDK=/path/to/FxPlug.sdk \
FXPLUG_FRAMEWORKS=/path/to/Frameworks ./scripts/build_plugin.sh
```

Command Line Tools로 arm64/x86_64 유니버설 앱과 확장을 빌드했습니다. SDK·런타임 프레임워크는 Apple 공식 배포본을 사용하며 저장소에 포함하지 않습니다. `resources/*.png`는 직접 만든 효과 브라우저 이미지입니다.

검증 결과:

- CPU 엔진 7개 테스트 그룹 및 UndefinedBehaviorSanitizer 통과.
- 실제 SDK와 IOSurface를 이용한 어댑터 테스트: temporal gain, 알파, 축소 출력, 오류 반환 객체 수명, Strength 0, 경계 스케줄링 통과.
- FCP에서 독립 테스트 보관함을 만들고 효과 적용 및 H.264 내보내기 2회 성공. 각 60프레임이며 모든 프레임이 서로 다릅니다.
- 반쪽만 깜빡이는 합성 비교 영상은 기본값에서 보정이 미미했습니다. Motion Sensitivity 2 / Scene Cut Threshold 0.99로 조절하면 출력의 평균 회색 밝기 변동계수가 0.10164 → 0.03099로 약 69.5% 감소했습니다. 특정 합성 입력의 결과이며 상용 제품 비교 수치가 아닙니다.
- `build/Clear Flicker Adjusted.mp4`: FCP에서 내보낸 테스트 결과.
- `build/demo/comparison.mp4`: CPU 엔진만으로 만든 비교 데모(왼쪽 입력, 오른쪽 보정).

1080p/4K 성능, HDR/광색역의 종합 색 정확도, 프록시, 트리밍·속도 변경·역재생, 다른 Mac 및 x86_64 실행은 아직 검증하지 않았습니다. Motion 앱에서의 문서 편집과 `.pkg` Installer 전체 실행도 별도 검증이 필요합니다. 패키지 내용·서명·고정 설치 경로는 검사했습니다.

## 근거 및 상세

- [검증 기록](docs/validation.md)
- [SDK/API 조사](docs/sdk-research.md)
- [REA 분석 기록](docs/rea-findings.md), [REA Evidence](docs/rea-evidence.json)
- [엔진 설명](core/README.md)

Flicker Free는 Digital Anarchy의 제품명입니다. Clear Flicker는 해당 업체의 제품·업데이트가 아닙니다.
