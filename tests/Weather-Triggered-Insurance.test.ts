
import { describe, expect, it } from "vitest";

const accounts = simnet.getAccounts();
const address1 = accounts.get("wallet_1")!;
const deployerAddress = accounts.get("deployer")!;

const contractName = "Weather-Triggered-Insurance";

describe("Weather-Triggered Insurance Contract with Policy Bundle Management", () => {
  it("ensures simnet is well initialised", () => {
    expect(simnet.blockHeight).toBeDefined();
  });

  it("should get next bundle ID (validates bundle feature exists)", () => {
    const { result } = simnet.callReadOnlyFn(
      contractName,
      "get-next-bundle-id",
      [],
      address1
    );
    expect(result).toBeOk(result.value);
  });
  
  it("should get bundle creation fee (validates bundle config exists)", () => {
    const { result } = simnet.callReadOnlyFn(
      contractName,
      "get-bundle-creation-fee",
      [],
      address1
    );
    expect(result).toBeOk(result.value);
  });
  
  it("should get bundle duration (validates bundle settings exist)", () => {
    const { result } = simnet.callReadOnlyFn(
      contractName,
      "get-bundle-duration",
      [],
      address1
    );
    expect(result).toBeOk(result.value);
  });
});
