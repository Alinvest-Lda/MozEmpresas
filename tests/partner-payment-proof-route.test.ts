import { beforeEach, describe, expect, it, vi } from "vitest";

const mocks=vi.hoisted(()=>({
  getUser:vi.fn(),
  orderMaybeSingle:vi.fn(),
  upload:vi.fn(),
  remove:vi.fn(),
  updateMaybeSingle:vi.fn(),
  updatePayload:vi.fn(),
}));

vi.mock("@/lib/supabase/server",()=>({
  createClient:vi.fn(async()=>{
    const orderChain={eq:vi.fn(),maybeSingle:mocks.orderMaybeSingle};
    orderChain.eq.mockReturnValue(orderChain);
    return {
      auth:{getUser:mocks.getUser},
      from:vi.fn(()=>({select:vi.fn(()=>orderChain)})),
    };
  }),
}));

vi.mock("@/lib/supabase/service-role",()=>({
  createServiceRoleClient:vi.fn(()=>{
    const updateChain={eq:vi.fn(),is:vi.fn(),select:vi.fn(),maybeSingle:mocks.updateMaybeSingle};
    updateChain.eq.mockReturnValue(updateChain);
    updateChain.is.mockReturnValue(updateChain);
    updateChain.select.mockReturnValue(updateChain);
    return {
      storage:{from:vi.fn(()=>({upload:mocks.upload,remove:mocks.remove}))},
      from:vi.fn(()=>({
        update:vi.fn((payload)=>{mocks.updatePayload(payload);return updateChain;}),
      })),
    };
  }),
}));

import { POST } from "@/app/api/parceiro/publicidade/comprovativo/route";

const USER="11111111-1111-4111-8111-111111111111";
const ORDER="33333333-3333-4333-8333-333333333333";
const ACCOUNT="22222222-2222-4222-8222-222222222222";

function request(file=new File([new TextEncoder().encode("%PDF-1.7 test")],"proof.pdf",{type:"application/pdf"}),origin="https://mozempresas.test") {
  const form=new FormData();
  form.set("order_id",ORDER);
  form.set("proof",file);
  return new Request("https://mozempresas.test/api/parceiro/publicidade/comprovativo",{
    method:"POST",
    headers:{origin},
    body:form,
  });
}

describe("B6.2 partner proof upload route",()=>{
  beforeEach(()=>{
    vi.clearAllMocks();
    mocks.getUser.mockResolvedValue({data:{user:{id:USER}}});
    mocks.orderMaybeSingle.mockResolvedValue({data:{
      id:ORDER,account_id:ACCOUNT,payment_method:"BANK_TRANSFER",status:"PENDING",proof_path:null,
    },error:null});
    mocks.upload.mockResolvedValue({data:{path:"uploaded"},error:null});
    mocks.remove.mockResolvedValue({data:[],error:null});
    mocks.updateMaybeSingle.mockResolvedValue({data:{id:ORDER},error:null});
  });

  it("stores a valid proof privately and records metadata without settling payment",async()=>{
    const response=await POST(request());
    const body=await response.json();
    expect(response.status).toBe(200);
    expect(body.ok).toBe(true);
    expect(mocks.upload).toHaveBeenCalledOnce();
    expect(mocks.updatePayload).toHaveBeenCalledWith(expect.objectContaining({
      proof_submitted_by:USER,
      proof_mime_type:"application/pdf",
    }));
  });

  it("rejects a cross-origin upload before reading the order",async()=>{
    const response=await POST(request(undefined,"https://attacker.test"));
    expect(response.status).toBe(403);
    expect(mocks.orderMaybeSingle).not.toHaveBeenCalled();
  });

  it("rejects unsupported or spoofed file content",async()=>{
    const unsupported=await POST(request(new File(["x"],"proof.txt",{type:"text/plain"})));
    expect(unsupported.status).toBe(415);
    const spoofed=await POST(request(new File(["not a pdf"],"proof.pdf",{type:"application/pdf"})));
    expect(spoofed.status).toBe(415);
    expect(mocks.upload).not.toHaveBeenCalled();
  });

  it("rejects orders that are not pending bank transfers or already have evidence",async()=>{
    mocks.orderMaybeSingle.mockResolvedValueOnce({data:{
      id:ORDER,account_id:ACCOUNT,payment_method:"MPESA",status:"PENDING",proof_path:null,
    },error:null});
    expect((await POST(request())).status).toBe(409);
    mocks.orderMaybeSingle.mockResolvedValueOnce({data:{
      id:ORDER,account_id:ACCOUNT,payment_method:"BANK_TRANSFER",status:"PENDING",proof_path:"existing.pdf",
    },error:null});
    expect((await POST(request())).status).toBe(409);
    expect(mocks.upload).not.toHaveBeenCalled();
  });

  it("removes an uploaded orphan when the conditional metadata write loses a race",async()=>{
    mocks.updateMaybeSingle.mockResolvedValue({data:null,error:null});
    const response=await POST(request());
    expect(response.status).toBe(409);
    expect(mocks.remove).toHaveBeenCalledOnce();
  });
});
