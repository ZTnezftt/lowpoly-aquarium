# 琉璃生态缸 · 生物 AI 审计与迁移设计

下文路径相对 godot_project。普通缸和潮汐缸共用环境、食物和邻居查询。海洋与小溪各自模拟，采集结算后才把生物带回主缸。

## 觅食与安全

- 鱼类先检查退潮风险。水位开始下降时就取消浅滩觅食和巡游目标。水中颗粒在咬合距离内检查遮挡，沉底食物按 food_registry 的稳定 ID 连续啄食 2.2 秒。单次啄食动画不打断计时，换目标或离开咬合范围会清零。
- 虾、蟹、螺、异形鱼每个模拟步调用一次 ForageBrain.tick，独立更新饥饿和冷却。evaluate_forage 负责验证食物与路线。螺和异形鱼去爬玻璃时，沿真实砂面检查去程和下缸后的出口。双向觅食的设计背景见[浅滩自主觅食](TIDAL_FORAGING.md)，回归见 tests/tidal_foraging_test.gd。
- 六角恐龙和海星按距离选择同区的食物，排除活动范围外的目标，并在接近时检查遮挡。水母、花园鳗各自用身体和口部的位置判断能否吃到漂浮颗粒。

## 运行顺序与数据所有权

1. scripts/aquarium_world.gd 持有场景、随机数、鱼群和各群体控制器。每步最多推进 0.05 秒，先更新群游锚点、饲料和过滤器。非编辑状态在鱼类更新前刷新障碍物。
2. scripts/fish_ai.gd 在移动前建立全体位置与速度的快照。ai/fish_neighbors.gd 使用该快照计算跨物种分离和同种聚群。食物按个体顺序结算，已被吃掉的份额立即不可用。
3. 主场景随后依次调用虾、蟹、底栖和特殊生物，再更新追踪镜头。造景期间主场景跳过鱼类更新，其他群体仍有各自的处理逻辑。统一调度前须验证编辑、恢复和切缸。
4. 展台使用单独的预览对象。镜头读取活体位置和节点。迁移时保持现有物种 ID、活体字典、投放返回值和计数接口。展台条目数不等于独立行为种类数。
5. ocean/ocean_motion.gd 在海洋场景复用物种特性和邻居查询。同种群游鱼共享目标，采集任意成员不会移除鱼群的目标。近底生物跟随局部海床，大型生物预留转身空间。礁石、桌形珊瑚、沉船主体和热泉烟囱采用包围盒，海藻与细枝未逐片检测。
6. creek/creek_foraging.gd 在浮漂入水后选择附近的鱼。等候时长影响接近速度，鱼游到饵附近才能试咬。上钩后的运动由 creek/fishing_rod.gd 接管。

## 按源码审计

| 入口 | 保留或已拆出的部分 | 后续处理 |
| --- | --- | --- |
| aquarium_world.gd、aquascape_designer.gd、tidal_tank.gd | 场景继续管理水位、造景与地形。每缸一个 ai/habitat.gd，统一常用查询和放鱼高度。编辑器原先也能转发潮汐地形查询 | 保留断崖两侧专用采样和几何约束，逐步收拢群体中直接读场景的代码 |
| hardscape.gd、filter_system.gd | 复用空间查询、推离、滑动和水流计算 | 障碍物近似检测适合局部避让，不能单独证明整条路线可达 |
| ai/species.gd、data/species.json | 53 份鱼类配置，含 32 种海洋生物。群体生物通过 CRITTER_GROUPS 映射到各自控制器 | 逐步迁移分散在群体脚本的速度、贴壁能力和安全水深。模型尺寸、材质仍由模型代码负责 |
| fish_ai.gd、ai/fish_motion.gd | 保留巡游、觅食、休息、避险和物种特性。分离力、水流、边界、避障、速度和姿态已拆出 | 继续拆分目标感知和选择。保留小丑鱼无有效海葵时自由巡游 |
| shrimp_colony.gd、crab_colony.gd | 复用虾的弹跳、蟹的横移和各自接地逻辑。ai/ground_motion.gd 共享转速及角加速度限制 | 分离模型生成、目标选择和位移。跳跃只允许运动模块写位置，落地复查砂面 |
| bottom_critters.gd | 保留螺与异形鱼不同的贴壁、转面和姿态处理 | 先拆螺的表面衔接，再拆异形鱼。切换接触面时连续更新朝向和高度 |
| exotic_fauna_pack.gd | 水母、六角恐龙和海星共用环境入口，保留各自动作 | 拆开模型与行为，按实际移动方式接入通行判断 |
| critter_surface.gd、ai/tidal_routes.gd | 网格封口留在模型工具。虾螺撤离寻路和鱼类撤离通道已独立 | 按移动能力补双向可达性判断。网格寻路只在需要路线时执行 |
| burrow_controller.gd | 魟鱼沿用普通缸砂面专用流程，单独处理投放 | 保留埋砂、唤醒和投放限制，暂不迁移 |
| fish_gallery.gd、fish_showroom.gd、creature_focus.gd | 图鉴、展台与特写属于显示和交互 | 验证两种风格、切换对象、退出追踪和预览隔离，避免预览改变活体状态 |

## 初始迁移计划（历史记录）

每一步可单独回退。优先替换重复判断，避免同时改动行为参数和运动算法。

1. **补齐环境与能力数据。** Habitat 实时提供水位、范围、砂面、水深、水流与坡面法线。水深保留负值表示露出水面。鱼群每步共用一次边界读数，局部采样仍按位置计算。物种表只存稳定参数，个体速度、当前目标和转向过程留在个体上。切缸、改尺寸和造景后复测。
2. **重写分散的通行判断。** 先用螺验证。输入当前位置、接触面、目标、移动能力与环境，输出能否抵达、下一段移动方式和落脚点。阻塞时允许停留或换目标。覆盖深浅双向、断崖被堵、半途退潮、玻璃转砂面。随后接虾蟹和游鱼，保留不同的运动算法。
3. **统一目标有效性和优先级。** 先处理危险，再检查当前目标是否仍存在且可达，最后才考虑觅食或自由活动。允许自然暂停。只保留完成当前动作必要的目标、计时和速度，不记录去过的地点。先迁小丑鱼无宿主、饲料消失和螺撤离三个案例。决策给方向或目标，运动负责写位置，外观读取运动结果。
4. **最后才接吸引物。** 未来由场景提供可观察的食物等目标。没有目标时保持自由行为。新增吸引物时单独验证有无目标、可达与不可达四种组合，不按潮位直接命令整群迁移。

## 验证与限制

在 godot_project 目录用 Godot 4.8 运行。结构调整前后各录一次，使用相同引擎和设备，替换输出文件名后用 cmp 比较。

```sh
godot --headless --script tests/ai_contract_test.gd
godot --headless --script tests/creature_feeding_test.gd
godot --headless --script tests/ocean_motion_test.gd
godot --headless --script tests/schooling_test.gd -- tide count=1000
godot --headless --script tests/ai_trace.gd -- /tmp/aquarium-before.txt
# 修改后
godot --headless --script tests/ai_trace.gd -- /tmp/aquarium-after.txt
cmp /tmp/aquarium-before.txt /tmp/aquarium-after.txt
```

位置记录适用于预期行为保持一致的重构。有意调整行为时，检查目标选择、运动连续性与空间边界。ocean_motion_test 用固定场景模拟 40 秒，再采集鱼群成员并检查后续巡游。渲染与采集流程另用图形模式运行 ocean_world_test、creek_foraging_test 和 creek_fishing_test。

回归脚本在 tests/ 下，文件名以 _test.gd 结尾。ai_contract 检查物种映射、跨缸查询和鼠鱼投放，normal_ai、fish_ai、fish_motion 覆盖鱼群，snail_motion、crustacean_motion、glass 覆盖底栖运动和贴壁，hardscape、habitat 覆盖障碍和栖息环境，showroom、focus 覆盖展台与追踪。检查成功标记和脚本错误，不能仅看进程退出码。
