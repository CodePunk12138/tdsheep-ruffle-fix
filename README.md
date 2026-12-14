# tdsheep-ruffle-fix

针对 [Ruffle](https://github.com/ruffle-rs/ruffle) 的一个 Flash Remoting 修复：**AMF0 序列化把 ActionScript 数组写成 ECMA array**，导致服务端把列表解析成字典。

用于让《保卫羊村》等使用 Flash Remoting 的老游戏在 Ruffle 下正常工作（建造、升级等带数组参数的操作）。

## 问题现象

游戏能加载、画面正常，但点塔升级提示「苦工不存在」，建造/派苦工等操作全部失效。

真 Flash 播放器下一切正常。

## 根因

`core/src/avm2/amf.rs` 中 `serialize_value` 的 Array 分支，AMF0 路径**始终**输出 ECMA array，并把所有元素塞进 `elements`：

```rust
} else {
    // TODO: is this right?
    AmfValue::ECMAArray {
        id,
        data: ECMAArrayObjectValue {
            dense: vec![],
            elements: values,   // 每个元素变成带字符串键 "0" / "1" 的条目
            length: len,
        },
    }
}
```

实际发出去的报文：

```
00 09 "slave_ids"      key
08 00 00 00 01         ECMA array, count 1
00 01 30               key "0"
02 00 14 "slave1|..."  value
00 00 09               end
```

服务端把它解码成 `{"0": "slave1|..."}`，取 `slave_ids` 列表时拿到空 → 「苦工不存在」。

## 修复

元素全是连续下标时，改用 strict array（`0x0a`）：

```rust
} else {
    let all_indexed = values
        .iter()
        .enumerate()
        .all(|(i, elem)| elem.name == i.to_string());
    if all_indexed {
        AmfValue::StrictArray {
            id: ObjectId::INVALID,
            values: values.into_iter().map(|elem| elem.value).collect(),
        }
    } else {
        AmfValue::ECMAArray {
            id,
            data: ECMAArrayObjectValue {
                dense: vec![],
                elements: values,
                length: len,
            },
        }
    }
}
```

修复后同一请求变成：

```
00 09 "slave_ids"
0a 00 00 00 01         strict array, count 1
02 00 14 "slave1|..."  value
```

服务端就能正确读到列表。真 Flash 在 AMF0 里也是这么写的，所以原版游戏没有问题。

## 验证

同账号、同会话直接构造两种请求对比：

| 编码 | 服务端返回 |
|---|---|
| ECMA array（原版） | `苦工不存在` |
| strict array（修复后） | `建筑正在建造中,请稍后`（说明 `slave_ids` 已被正确识别） |

装上编译产物后，游戏内升级、建造恢复正常。

## 应用补丁

```bash
git clone --depth 1 https://github.com/ruffle-rs/ruffle.git
cd ruffle
git apply /path/to/patch/0001-amf0-strict-array.patch
```

补丁基于 commit `c2a0269a`（Ruffle 0.8.0）。

## 构建

需要：

- Rust（含 `wasm32-unknown-unknown` 目标）
- wasm-bindgen-cli，版本必须与 `Cargo.lock` 里的一致（当前为 `0.2.127`）
- Node.js 18+

```bash
cd web
npm install
npm run build
```

或直接运行仓库里的 `build.ps1`（Windows，自动完成上述步骤）。

产物：

```
web/packages/extension/dist/ruffle_extension.zip   浏览器扩展
web/packages/selfhosted/dist/                      自托管版本（ruffle.js + wasm）
```

## 安装

`dist/` 下附带了基于本补丁编译好的版本，也可自行构建：

| 文件 | 说明 |
|---|---|
| `ruffle_extension.zip` | Chromium 扩展包，解压后「加载解压缩的扩展」 |
| `ruffle_patched.crx` | 已签名的 CRX，用于支持侧载的浏览器（如 Kiwi、Mises） |

安装步骤：

1. 取 `web/packages/extension/dist/ruffle_extension.zip` 并解压
2. 打开 `edge://extensions` 或 `chrome://extensions`
3. 开启开发者模式 → 加载解压缩的扩展 → 选择解压目录
4. **禁用商店版 Ruffle**（同时启用会冲突）

> CRX 使用项目维护者自签名的密钥，并非商店签名，首次安装会提示来源未知。
> 签名私钥不随仓库分发；换密钥重新打包会让扩展 ID 变化，等同于重装。

## 已知限制

- 只修了 `NetConnection.call` 走的数组序列化路径；`addHeader` 里同样硬编码 AMF0 的地方没有改动（本游戏用不到）
- 不涉及 AMF3 报文写出（`flash-lso` 的 packet writer 只支持 AMF0 正文），因此没有绕道 AMF3
- 其他 Ruffle 已知问题（如 AMF0 `Reference` 反序列化未实现）不在本补丁范围内

## 上游

问题描述与复现步骤见 [docs/ruffle_issue.md](docs/ruffle_issue.md)，可直接提交到 [ruffle-rs/ruffle](https://github.com/ruffle-rs/ruffle/issues/new)。

## 许可

本仓库只包含补丁、文档与编译产物。Ruffle 本体采用 MIT / Apache-2.0 双许可，编译产物随附原项目许可；修改部分同样以 MIT / Apache-2.0 提供。

游戏相关内容（《保卫羊村》）版权归其权利人所有，本仓库不含游戏资源。
