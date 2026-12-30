# Pith 工程约定

## macOS 原生应用构建与缓存规范

- **源码与编译缓存彻底分离**：禁止在仓库目录内保留编译缓存（SwiftPM `.build/`、Xcode `build/DerivedData`、Rust `target/` 或默认安装时的重复 `dist/Pith.app`），保持项目目录轻量（`< 5 MB`）。
- **统一系统缓存落点**：编译中间目录统一指向 `~/Library/Developer/Xcode/DerivedData/Pith-Build`（由 macOS「系统设置 → 储存空间 → 开发者」统一管理，且自动排除出 Time Machine）；SwiftPM 显式传入 `--cache-path "$HOME/Library/Caches/org.swift.swiftpm"`。
- **禁止构建后自动 clean**：日常增量构建与测试保留外部热缓存，避免反复全量重编造成无效 SSD 写入磨损；仅在长期封版归档时按需运行 `make clean-derived`。
- **架构与部署约定**：仅编译 Apple Silicon 原生架构（`arm64`，不编 `x86_64` / Universal）；Release 构建完成后默认通过 `ditto` 原子部署至 `/Applications/Pith.app` 并调用 `lsregister` 刷新系统索引（仅构建不安装时用 `make build-only` / `--no-install`）。
- **统一命令入口**：日常构建与测试统一使用根目录 `Makefile`（`make build`、`make build-only`、`make test`、`make clean`、`make clean-derived`）。
