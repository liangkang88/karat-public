// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * KARAT · 代币元数据登记（R-META-1）
 *
 * 只做三件事：
 *   1. 存「头像 CID + 简介」这两个事实，图片本体永不进链；
 *   2. 用 ECDSA 签名把每次写入绑到同一个提交地址上（首次写入即绑定，之后只能同一个私钥改）；
 *   3. 每次写入都发事件 —— 历史就是事件日志，不存旧版本，不需要后端。
 *
 * 边界（写进合约注释里，避免后来者扩权）：
 *   - 不动代币合约、不碰任何资金、不读代币状态（代币可能有也可能没有 owner()）；
 *   - 本合约无法在链上证明「提交者 == 代币的 Deployed 事件里的 deployer」，这一步由前端扫
 *     `event Deployed(address indexed deployer, string, string)` 后比对并显示「一致 / 不一致」；
 *     链上能做的是：同一个 token 的元数据只能被**同一个地址**反复修改，别人无法抢占改写。
 *
 * 签名摘要（EIP-712 typed data，65 字节紧凑签名）：
 *   domain  = { name: "KARAT Metadata Registry", version: "1", chainId, verifyingContract: address(this) }
 *   message = Submission(address token,string cid,bytes32 descHash,uint256 nonce)
 *   digest  = keccak256("\x19\x01" || domainSeparator || structHash)
 *
 * 为什么用 EIP-712 而不是 EIP-191 personal_sign(裸 digest)：后者在钱包里只显示一串 hex，
 * 用户没法核对「我在给哪个币登记什么」；EIP-712 能让钱包逐字段展示 token/cid/descHash/nonce。
 * 防重放不靠前缀：chainId 与 verifyingContract 都在 domain 里，nonce 单调。
 *
 * 前端用 viem：`wallet.signTypedData({ domain, types, primaryType: 'Submission', message })`，
 * 与本地 `buildRegistryTypedData` 产出的是同一份；`buildRegistryDigest` 也按 EIP-712 算。
 */
contract TokenMetadataRegistry {
    struct Record {
        string cid; // 头像 CID（ipfs:// 之后的部分）；空串表示没有头像
        string desc; // 简介正文，UTF-8 字节数 <= MAX_DESC_BYTES
        bytes32 descHash; // 签名承诺过的 desc 摘要，用来核对「文本与签名一致」
        address submitter; // 最近一次写入的签名人
        uint64 updatedAt; // 写入所在区块时间
        uint32 version; // 从 1 开始，每写一次 +1
    }

    /// 简介上限：280 字节（≈93 个汉字），够写一句话，不至于把 gas 抬爆。
    uint256 public constant MAX_DESC_BYTES = 280;
    /// secp256k1 半阶，用于拒绝可延展（malleable）签名。
    uint256 private constant SECP256K1_HALF_N =
        0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;

    /// EIP-712 域。名字与版本一旦上线就不能改 —— 改了所有旧签名作废，链上也读不回来。
    string public constant DOMAIN_NAME = 'KARAT Metadata Registry';
    string public constant DOMAIN_VERSION = '1';
    bytes32 private constant DOMAIN_TYPEHASH =
        keccak256('EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)');
    /// 与 Submission 去掉 signer 后的字段顺序严格一致；改这里必须同步改前端 buildRegistryTypedData。
    bytes32 private constant SUBMISSION_TYPEHASH =
        keccak256('Submission(address token,string cid,bytes32 descHash,uint256 nonce)');

    mapping(address => Record) private _records;
    /// token => 首次写入的签名人；默认不可更换，唯一例外见 `OVERRIDE_WINDOW`。
    mapping(address => address) public boundSubmitter;
    /// signer => 已用过的 nonce 计数；签名必须带当前 nonce，用掉即 +1，重放会失败。
    mapping(address => uint256) public nonces;
    /// token => 首次绑定的区块时间；纠错窗口从这一刻起算。
    mapping(address => uint64) public boundAt;
    /// token => 纠错是否已用掉（只给一次，避免 owner 无限次改绑）。
    mapping(address => bool) public overrideUsed;

    /**
     * 纠错窗口：首次绑定后 30 天内，**代币合约自己的 owner()** 可以把绑定改到自己名下，只给一次。
     *
     * 为什么只认 owner()：链上没有「谁部署了这个代币」的查询接口（事件不能在被调合约里扫），
     * 而 `owner()` 是唯一能被 `staticcall` 当场验证的权威。没有 owner()（或 owner 已放弃）的代币，
     * 纠错路径自动不可用 —— 与不加这个功能时等价，不会因为读不到而放宽校验。
     */
    uint64 public constant OVERRIDE_WINDOW = 30 days;

    event Registered(
        address indexed token,
        address indexed submitter,
        string cid,
        bytes32 descHash,
        uint32 version
    );
    event Updated(
        address indexed token,
        address indexed submitter,
        string cid,
        bytes32 descHash,
        uint32 version
    );
    /// 绑定被纠错转移：from 是原提交者，to 是代币 owner（也是本笔的签名人）。
    event SubmitterOverridden(address indexed token, address indexed from, address indexed to);

    error ZeroToken();
    error EmptyPayload();
    error DescTooLong(uint256 length);
    error BadSignature();
    error NotBoundSubmitter(address expected, address got);
    error StaleNonce(uint256 expected, uint256 got);
    /// 简介正文与签名承诺的 descHash 不一致。没有这条检查，「签名承诺的文本」就只是句注释。
    error DescHashMismatch();

    /// @notice 读取当前记录；未登记过的 token 返回全零（version == 0）。
    function recordOf(address token) external view returns (Record memory) {
        return _records[token];
    }

    /// 提交载荷。打包成一个 struct 而不是六个参数，原因是六个参数 + 若干局部变量会触发
    /// 「stack too deep」；同时让前端的 ABI 编码只有一项，不容易错位。
    struct Submission {
        address token;
        address signer;
        string cid;
        string desc;
        bytes32 descHash;
        uint256 nonce;
    }

    /// @notice 首次登记与后续更新走同一个入口。
    /// @param s 载荷（见 Submission）
    /// @param sig 对 EIP-712 digest 的 65 字节签名；digest 见文件头
    function submit(Submission calldata s, bytes calldata sig) external returns (uint32 version) {
        if (s.token == address(0)) revert ZeroToken();
        if (bytes(s.cid).length == 0 && bytes(s.desc).length == 0) revert EmptyPayload();
        if (bytes(s.desc).length > MAX_DESC_BYTES) revert DescTooLong(bytes(s.desc).length);
        // 正文必须与签名承诺的摘要一致：否则「签名承诺过的文本」就只是注释，
        // 提交者能签 hash(A) 却把 B 存进去，读者看到的正文与签名脱钩。
        if (keccak256(bytes(s.desc)) != s.descHash) revert DescHashMismatch();

        // 必须声明签名人并与之相等：否则伪造/跨合约重放的载荷会被恢复成「某个随机地址」，
        // 在首次登记时把这个随机地址绑成 token 的提交者（已实测复现过这种抢注）。
        address signer = _recover(_digest(s), sig);
        if (signer != s.signer) revert BadSignature();

        // nonce 只认签名人自己那一份：先恢复并核对签名人，再核 nonce，重放必然撞 StaleNonce。
        uint256 expectedNonce = nonces[signer];
        if (s.nonce != expectedNonce) revert StaleNonce(expectedNonce, s.nonce);

        address bound = boundSubmitter[s.token];
        Record storage rec = _records[s.token];
        bool first = rec.submitter == address(0);
        if (first) {
            boundSubmitter[s.token] = signer;
            boundAt[s.token] = uint64(block.timestamp);
        } else if (signer != bound) {
            // 唯一例外：代币 owner() 在窗口内纠错一次（见 OVERRIDE_WINDOW）。
            // 读不到 owner() 一律不放行 —— 「读不到」不等于「是 owner」。
            bool allowed =
                !overrideUsed[s.token] &&
                block.timestamp <= uint256(boundAt[s.token]) + uint256(OVERRIDE_WINDOW) &&
                _isTokenOwner(s.token, signer);
            if (!allowed) revert NotBoundSubmitter(bound, signer);
            overrideUsed[s.token] = true;
            boundSubmitter[s.token] = signer;
            emit SubmitterOverridden(s.token, bound, signer);
        }

        nonces[signer] = s.nonce + 1;

        version = rec.version + 1;
        rec.cid = s.cid;
        rec.desc = s.desc;
        rec.descHash = s.descHash;
        rec.submitter = signer;
        rec.updatedAt = uint64(block.timestamp);
        rec.version = version;

        if (first) {
            emit Registered(s.token, signer, s.cid, s.descHash, version);
        } else {
            emit Updated(s.token, signer, s.cid, s.descHash, version);
        }
    }

    /// @notice EIP-712 域分隔符。前端可以先读它跟本地算的对齐，对齐不上就别签。
    function domainSeparator() external view returns (bytes32) {
        return _domainSeparator();
    }

    function _domainSeparator() private view returns (bytes32) {
        return
            keccak256(
                abi.encode(
                    DOMAIN_TYPEHASH,
                    keccak256(bytes(DOMAIN_NAME)),
                    keccak256(bytes(DOMAIN_VERSION)),
                    block.chainid,
                    address(this)
                )
            );
    }

    /// structHash 与 SUBMISSION_TYPEHASH 的字段顺序严格一致（signer 不进摘要：它就是签名人本身）。
    function _digest(Submission calldata s) private view returns (bytes32) {
        bytes32 structHash = keccak256(
            abi.encode(SUBMISSION_TYPEHASH, s.token, keccak256(bytes(s.cid)), s.descHash, s.nonce)
        );
        return keccak256(abi.encodePacked('\x19\x01', _domainSeparator(), structHash));
    }

    /**
     * 代币合约的 owner()（selector 0x8da5cb5b）是否等于 who。
     *
     * 三条都必须满足才算：调用成功、返回 32 字节、解析出的地址等于 who。
     * 没有 owner() 代币（或 owner 已放弃到零地址）→ false，纠错路径自动关闭。
     */
    function _isTokenOwner(address token, address who) private view returns (bool) {
        (bool ok, bytes memory ret) = token.staticcall(abi.encodeWithSelector(0x8da5cb5b));
        if (!ok || ret.length != 32) return false;
        address owner = address(uint160(uint256(bytes32(ret))));
        return owner != address(0) && owner == who;
    }

    /// 65 字节紧凑签名恢复；拒绝 v 越界、s 高位（可延展）、零地址与长度不符。
    function _recover(bytes32 hash, bytes calldata sig) private pure returns (address) {
        if (sig.length != 65) revert BadSignature();
        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly {
            r := calldataload(sig.offset)
            s := calldataload(add(sig.offset, 32))
            v := byte(0, calldataload(add(sig.offset, 64)))
        }
        if (v < 27) v += 27;
        if (v != 27 && v != 28) revert BadSignature();
        if (uint256(s) > SECP256K1_HALF_N) revert BadSignature();
        address signer = ecrecover(hash, v, r, s);
        if (signer == address(0)) revert BadSignature();
        return signer;
    }
}
