// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {Deploy} from "../script/Deploy.s.sol";

contract DeployTest is Test {
    Deploy internal deploy;

    function setUp() public {
        deploy = new Deploy();
    }

    function test_rejectsUnsupportedChain() public {
        vm.chainId(1);
        vm.expectRevert(abi.encodeWithSelector(Deploy.UnsupportedChain.selector, 1));
        deploy.run();
    }

    function test_selectsArbitrumSepoliaManager() public {
        _expectMissingManager(421614, 0xFB3e0C6F74eB1a21CC1Da29aeC80D2Dfe6C9a317);
    }

    function test_preservesBaseManager() public {
        _expectMissingManager(8453, 0x498581fF718922c3f8e6A244956aF099B2652b2b);
    }

    function _expectMissingManager(uint256 chainId, address poolManager) internal {
        vm.chainId(chainId);
        vm.etch(poolManager, "");
        vm.expectRevert(abi.encodeWithSelector(Deploy.MissingPoolManager.selector, poolManager));
        deploy.run();
    }
}
