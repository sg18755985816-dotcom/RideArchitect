import Foundation
import SwiftUI

// MARK: - 软考高级·系统架构设计师 9大核心知识域

enum ArchitectCategory: String, Codable, CaseIterable, Identifiable {
    case architectureStyle = "architecture_style"
    case distributedHighConcurrency = "distributed_high_concurrency"
    case designPatterns = "design_patterns"
    case databaseStorage = "database_storage"
    case securityArchitecture = "security_architecture"
    case reliabilityPerformance = "reliability_performance"
    case softwareEngineering = "software_engineering"
    case cloudNetwork = "cloud_network"
    case ipStandards = "ip_standards"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .architectureStyle: return "软件架构风格与评估"
        case .distributedHighConcurrency: return "分布式与高并发架构"
        case .designPatterns: return "面向对象与设计模式"
        case .databaseStorage: return "数据库与数据架构"
        case .securityArchitecture: return "信息安全与零信任"
        case .reliabilityPerformance: return "可靠性与性能评估"
        case .softwareEngineering: return "软件工程与需求开发"
        case .cloudNetwork: return "云计算与计算机网络"
        case .ipStandards: return "知识产权与架构前沿"
        }
    }

    var shortTitle: String {
        switch self {
        case .architectureStyle: return "架构风格"
        case .distributedHighConcurrency: return "分布式高并发"
        case .designPatterns: return "设计模式"
        case .databaseStorage: return "数据库架构"
        case .securityArchitecture: return "信息安全"
        case .reliabilityPerformance: return "可靠性性能"
        case .softwareEngineering: return "软件工程"
        case .cloudNetwork: return "云与网络"
        case .ipStandards: return "知产与前沿"
        }
    }

    var iconName: String {
        switch self {
        case .architectureStyle: return "building.2.crop.circle.fill"
        case .distributedHighConcurrency: return "network"
        case .designPatterns: return "square.grid.3x3.topleft.filled"
        case .databaseStorage: return "cylinder.split.1x2.fill"
        case .securityArchitecture: return "lock.shield.fill"
        case .reliabilityPerformance: return "gauge.with.dots.needle.67percent"
        case .softwareEngineering: return "hammer.circle.fill"
        case .cloudNetwork: return "cloud.fill"
        case .ipStandards: return "doc.text.magnifyingglass"
        }
    }

    var accentColor: Color {
        switch self {
        case .architectureStyle: return Color(red: 0.22, green: 0.72, blue: 0.98)
        case .distributedHighConcurrency: return Color(red: 0.98, green: 0.56, blue: 0.22)
        case .designPatterns: return Color(red: 0.66, green: 0.45, blue: 0.98)
        case .databaseStorage: return Color(red: 0.16, green: 0.80, blue: 0.58)
        case .securityArchitecture: return Color(red: 0.96, green: 0.34, blue: 0.42)
        case .reliabilityPerformance: return Color(red: 0.96, green: 0.78, blue: 0.20)
        case .softwareEngineering: return Color(red: 0.36, green: 0.64, blue: 0.98)
        case .cloudNetwork: return Color(red: 0.20, green: 0.82, blue: 0.86)
        case .ipStandards: return Color(red: 0.88, green: 0.48, blue: 0.78)
        }
    }

    /// 本知识域核心考点提要（横屏右侧文字面板展示，与题库考点对齐）
    var keyPoints: [String] {
        switch self {
        case .architectureStyle:
            return [
                "质量属性场景六要素与效用树，ATAM / SAAM / CBAM 评估方法的区别",
                "常见架构风格：分层、管道-过滤器、事件驱动、黑板、C/S 与 B/S 的适用场景",
                "4+1 视图模型：逻辑、开发、进程、物理、场景视图各描述什么",
                "敏感点、权衡点、风险与非风险的判定（ATAM 高频题）"
            ]
        case .distributedHighConcurrency:
            return [
                "CAP 定理与 BASE 理论：分区容错下一致性与可用性的取舍、最终一致性",
                "一致性协议：Paxos / Raft 选主与日志复制，2PC / 3PC / TCC / Saga 分布式事务",
                "高并发治理：缓存穿透/击穿/雪崩、限流、熔断、降级、消息队列削峰填谷",
                "微服务拆分原则、服务注册发现、分布式 ID 与分布式锁、链路追踪"
            ]
        case .designPatterns:
            return [
                "SOLID 原则：单一职责、开闭、里氏替换、接口隔离、依赖倒置",
                "创建型模式：工厂、抽象工厂、单例、建造者、原型各自解决的问题",
                "结构型模式：适配器、装饰、代理、外观、组合、桥接、享元的区分",
                "行为型模式：观察者、策略、模板方法、命令、状态；UML 类图关系与时序图"
            ]
        case .databaseStorage:
            return [
                "关系范式 1NF~BCNF 与反范式设计，ER 模型到关系模式的转换",
                "B+ 树索引原理、MVCC、事务 ACID 与四种隔离级别的并发问题",
                "分库分表策略、读写分离、主从复制与数据一致性",
                "NoSQL 选型（键值/文档/列族/图）、数据仓库与 OLAP、湖仓一体"
            ]
        case .securityArchitecture:
            return [
                "对称加密（AES/国密 SM4）、非对称加密（RSA/SM2）、哈希与数字签名、PKI 证书体系",
                "身份认证与授权：OAuth 2.0、JWT、单点登录 SSO、RBAC 权限模型",
                "常见攻击与防护：SQL 注入、XSS、CSRF、重放攻击、中间人攻击",
                "等保 2.0 分级要求、零信任架构（SDP、微隔离、持续验证）"
            ]
        case .reliabilityPerformance:
            return [
                "可用性计算：串联/并联系统可靠度、MTBF 与 MTTR 的关系",
                "性能指标：吞吐量、响应时间、并发用户数，阿姆达尔定律",
                "负载均衡算法、集群与冗余设计、心跳检测与故障恢复",
                "容灾备份等级、RPO 与 RTO 的含义及设计取舍"
            ]
        case .softwareEngineering:
            return [
                "需求工程：获取、分析、规格说明、验证，需求变更管理",
                "开发模型：瀑布、增量、螺旋、敏捷 Scrum/XP、DevOps 流水线",
                "软件测试策略与质量保证，CMMI 成熟度等级",
                "软件维护类型（纠错/适应/完善/预防）、遗留系统演化与重构"
            ]
        case .cloudNetwork:
            return [
                "云服务模型 IaaS / PaaS / SaaS，虚拟化、容器 Docker 与 Kubernetes 编排",
                "云原生：微服务、服务网格、Serverless、不可变基础设施",
                "TCP/IP 协议栈、HTTP/HTTPS、DNS 解析、CDN 加速原理",
                "SDN / NFV、边缘计算与云边协同的适用场景"
            ]
        case .ipStandards:
            return [
                "著作权、专利权、商标权、商业秘密的保护对象与期限区别",
                "软件著作权归属：职务作品、委托开发、合作开发的权利约定",
                "标准分类与层级：国际标准、国家标准、行业标准、团体/企业标准",
                "架构前沿：DDD 限界上下文与聚合、大模型应用架构与 RAG"
            ]
        }
    }

    /// 根据导入视频文件名自动匹配最可能的软考架构师章节
    static func infer(from filename: String) -> ArchitectCategory {
        let lower = filename.lowercased()

        let keywordMap: [(ArchitectCategory, [String])] = [
            (.distributedHighConcurrency, ["分布式", "高并发", "微服务", "缓存", "redis", "kafka", "mq", "消息队列", "限流", "熔断", "cap", "raft", "paxos", "一致性", "事务"]),
            (.databaseStorage, ["数据库", "mysql", "sql", "范式", "索引", "分库", "分表", "nosql", "数据仓库", "湖仓", "mvcc", "b+树"]),
            (.designPatterns, ["设计模式", "uml", "面向对象", "solid", "工厂", "单例", "观察者", "代理", "装饰", "策略"]),
            (.securityArchitecture, ["安全", "加密", "rsa", "aes", "国密", "签名", "证书", "pki", "oauth", "零信任", "等保", "攻击", "防注入"]),
            (.reliabilityPerformance, ["可靠", "性能", "可用性", "负载均衡", "mtbf", "mttr", "灾备", "串联", "并联", "阿姆达尔", "吞吐"]),
            (.softwareEngineering, ["软件工程", "需求", "敏捷", "scrum", "devops", "测试", "维护", "cmmi", "开发模型"]),
            (.cloudNetwork, ["云", "k8s", "kubernetes", "docker", "容器", "网格", "网络", "tcp", "http", "cdn", "sdn"]),
            (.ipStandards, ["知识产权", "专利", "著作权", "商标", "商业秘密", "法律", "标准", "ddd", "领域驱动", "鸿蒙", "大模型", "论文"]),
            (.architectureStyle, ["架构", "风格", "atam", "saam", "cbam", "质量属性", "分层", "管道", "黑板", "事件驱动", "soa", "mvc", "mvvm"])
        ]

        for (category, keywords) in keywordMap {
            if keywords.contains(where: { lower.contains($0) }) {
                return category
            }
        }
        return .architectureStyle
    }
}

// MARK: - Exam Question Model

struct ExamQuestion: Identifiable, Codable, Equatable {
    let id: String
    let category: ArchitectCategory
    let stem: String
    let options: [String]
    let correctIndex: Int
    let explanation: String
    let difficulty: Int // 1: 基础, 2: 核心, 3: 进阶
    let tag: String

    var optionLetters: [String] { ["A", "B", "C", "D"] }

    var difficultyLabel: String {
        switch difficulty {
        case 1: return "基础考点"
        case 2: return "高频核心"
        default: return "综合进阶"
        }
    }
}

// MARK: - Quiz Progress & Statistics

struct QuestionStat: Codable, Equatable {
    var attempts: Int = 0
    var correctCount: Int = 0
    var isMarkedWrong: Bool = false
    var lastAnsweredAt: Date? = nil
}

struct QuizUserProgress: Codable, Equatable {
    var statsByQuestionId: [String: QuestionStat] = [:]
    var totalSessionsCompleted: Int = 0

    var totalAnswered: Int {
        statsByQuestionId.values.reduce(0) { $0 + $1.attempts }
    }

    var totalCorrect: Int {
        statsByQuestionId.values.reduce(0) { $0 + $1.correctCount }
    }

    var accuracyPercent: Int {
        guard totalAnswered > 0 else { return 0 }
        return Int((Double(totalCorrect) / Double(totalAnswered) * 100.0).rounded())
    }

    var wrongQuestionIds: Set<String> {
        Set(statsByQuestionId.filter { $0.value.isMarkedWrong }.keys)
    }
}

// MARK: - Protocol for Future AI Quiz Generation Extensibility

protocol QuizQuestionProvider {
    func questions(for category: ArchitectCategory, count: Int) -> [ExamQuestion]
}
