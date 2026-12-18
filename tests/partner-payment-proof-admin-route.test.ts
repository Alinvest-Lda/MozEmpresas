import { beforeEach, describe, expect, it, vi } from "vitest";

const mocks=vi.hoisted(()=>({
  getSuperAdminContext:vi.fn(),
  orderMaybeSingle:vi.fn(),
  createSignedUrl:vi.fn(),
}));

vi.mock("@/lib/auth/super-admin",()=>({
  getSuperAdminContext:mocks.getSuperAdminContext,
}));

vi.mock("@/lib/supabase/service-role",()=>({
  createServiceRoleClient:vi.fn(()=>({
    storage:{from:vi.fn(()=>({createSignedUrl:mocks.createSignedUrl}))},
  })),
}));

import { GET } from "@/app/api/admin/partner-ad-payment-orders/[id]/proof/route";

const ORDER="33333333-3333-4333-8333-333333333333";
const PATH="20000000-0000-4000-8000-000000000001/"+ORDER+"/proof.pdf";

function context(authorized=true) {
  return {
    authorized,
    supabase:{
      from:vi.fn(()=>({
        select:vi.fn(()=>({
          eq:vi.fn(()=>({maybeSingle:mocks.orderMaybeSingle})),
        })),
      })),
    },
  };
}

describe("B6.2 Super Admin proof access route",()=>{
  beforeEach(()=>{
    vi.clearAllMocks();
    mocks.getSuperAdminContext.mockResolvedValue(context(true));
    mocks.orderMaybeSingle.mockResolvedValue({data:{proof_path:PATH},error:null});
    mocks.createSignedUrl.mockResolvedValue({data:{signedUrl:"https://storage.test/signed-proof"},error:null});
  });

  it("denies access to users without Super Admin authorization",async()=>{
    mocks.getSuperAdminContext.mockResolvedValue(context(false));
    const response=await GET(new Request("https://mozempresas.test"),{params:Promise.resolve({id:ORDER})});
    expect(response.status).toBe(403);
    expect(mocks.orderMaybeSingle).not.toHaveBeenCalled();
  });

  it("returns not found when the payment order has no proof",async()=>{
    mocks.orderMaybeSingle.mockResolvedValue({data:{proof_path:null},error:null});
    const response=await GET(new Request("https://mozempresas.test"),{params:Promise.resolve({id:ORDER})});
    expect(response.status).toBe(404);
    expect(mocks.createSignedUrl).not.toHaveBeenCalled();
  });

  it("issues a short-lived private download redirect for an authorized reviewer",async()=>{
    const response=await GET(new Request("https://mozempresas.test"),{params:Promise.resolve({id:ORDER})});
    expect(response.status).toBe(303);
    expect(response.headers.get("location")).toBe("https://storage.test/signed-proof");
    expect(response.headers.get("cache-control")).toContain("no-store");
    expect(mocks.createSignedUrl).toHaveBeenCalledWith(PATH,60,{download:true});
  });
});
